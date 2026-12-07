#include <sourcemod>
#include <dhooks>

#pragma semicolon 1
#pragma newdecls required

#define CHAPTER_RELOAD_DELAY 0.1
#define FINALE_RELOAD_DELAY 10.0
#define CHAT_HINT_DELAY 4.0

public Plugin myinfo =
{
    name = "L4D2 Fix Map",
    description = "Keeps a Left 4 Dead 2 server on the selected chapter",
    version = "1.2.0"
};

char g_LockedMap[PLATFORM_MAX_PATH];
ConVar g_HibernateWhenEmpty;
char g_PreviousHibernateValue[32];
Handle g_ReloadTimer;
Handle g_ChatHintTimers[MAXPLAYERS + 1];
DynamicDetour g_ChapterTransition;
Database g_LockDatabase;
DBStatement g_SaveLock;

public void OnPluginStart()
{
    if (GetEngineVersion() != Engine_Left4Dead2)
    {
        SetFailState("L4D2 Fix Map requires Left 4 Dead 2.");
    }

    g_HibernateWhenEmpty = FindConVar("sv_hibernate_when_empty");
    if (g_HibernateWhenEmpty == null)
    {
        SetFailState("Could not find sv_hibernate_when_empty.");
    }

    GameData gameData = new GameData("l4d2_fix_map");
    if (gameData == null)
    {
        SetFailState("Could not load gamedata/l4d2_fix_map.txt.");
    }
    g_ChapterTransition = DynamicDetour.FromConf(gameData, "InfoChangelevel::StartChangeLevel");
    delete gameData;
    if (g_ChapterTransition == null || !g_ChapterTransition.Enable(Hook_Pre, OnChapterTransition))
    {
        SetFailState("Could not hook the L4D2 chapter transition.");
    }

    char error[256];
    g_LockDatabase = SQLite_UseDatabase("l4d2_fix_map", error, sizeof(error));
    if (g_LockDatabase == null)
    {
        SetFailState("Could not open the chapter lock database: %s", error);
    }
    if (!SQL_FastQuery(g_LockDatabase, "CREATE TABLE IF NOT EXISTS map_lock (id INTEGER PRIMARY KEY CHECK (id = 1), map TEXT NOT NULL, hibernate TEXT NOT NULL)"))
    {
        SQL_GetError(g_LockDatabase, error, sizeof(error));
        SetFailState("Could not create the chapter lock table: %s", error);
    }
    g_SaveLock = SQL_PrepareQuery(g_LockDatabase, "INSERT OR REPLACE INTO map_lock (id, map, hibernate) VALUES (1, ?, ?)", error, sizeof(error));
    if (g_SaveLock == null)
    {
        SetFailState("Could not prepare the chapter lock save: %s", error);
    }

    g_HibernateWhenEmpty.AddChangeHook(OnHibernateChanged);
    RegAdminCmd("sm_fix", Command_Fix, ADMFLAG_CHANGEMAP, "sm_fix <this|stop>");
    AddCommandListener(OnMapCommand, "map");
    AddCommandListener(OnMapCommand, "changelevel");
    AddCommandListener(OnMapCommand, "changelevel2");
    AddCommandListener(OnMapCommand, "sm_map");
    HookEvent("round_start", Event_RoundStart, EventHookMode_PostNoCopy);
    HookEvent("map_transition", Event_ChapterFinished, EventHookMode_PostNoCopy);
    HookEvent("finale_win", Event_ChapterFinished, EventHookMode_PostNoCopy);
}

public void Event_RoundStart(Event event, const char[] name, bool dontBroadcast)
{
    for (int client = 1; client <= MaxClients; client++)
    {
        if (IsClientInGame(client) && !IsFakeClient(client))
        {
            ScheduleChatHint(client);
        }
    }
}

public void OnClientPostAdminCheck(int client)
{
    if (!IsFakeClient(client))
    {
        ScheduleChatHint(client);
    }
}

public void OnClientDisconnect(int client)
{
    delete g_ChatHintTimers[client];
}

void ScheduleChatHint(int client)
{
    // A join and a round start can occur together while the client is loading.
    delete g_ChatHintTimers[client];
    g_ChatHintTimers[client] = CreateTimer(CHAT_HINT_DELAY, Timer_ShowChatHint, GetClientSerial(client), TIMER_FLAG_NO_MAPCHANGE);
}

public Action Timer_ShowChatHint(Handle timer, int serial)
{
    int client = GetClientFromSerial(serial);
    if (client != 0)
    {
        g_ChatHintTimers[client] = null;
        if (IsClientInGame(client) && CheckCommandAccess(client, "sm_fix", ADMFLAG_CHANGEMAP))
        {
            PrintToChat(client, "\x01[章节锁定] \x05!fix this \x01锁定本章  \x05!fix stop \x01解除锁定");
        }
    }

    return Plugin_Stop;
}

public Action Command_Fix(int client, int args)
{
    char option[8];
    if (args == 1)
    {
        GetCmdArg(1, option, sizeof(option));
    }

    if (StrEqual(option, "this", false))
    {
        char map[PLATFORM_MAX_PATH];
        GetCurrentMap(map, sizeof(map));
        if (map[0] == '\0' || !IsMapValid(map))
        {
            ReplyToCommand(client, "[Fix Map] 请等当前章节加载完成后再锁定。");
            return Plugin_Handled;
        }
        if (!IsSafeMapName(map))
        {
            ReplyToCommand(client, "[Fix Map] 当前地图名无法用于安全换图。");
            return Plugin_Handled;
        }

        if (g_LockedMap[0] == '\0')
        {
            g_HibernateWhenEmpty.GetString(g_PreviousHibernateValue, sizeof(g_PreviousHibernateValue));
        }
        g_SaveLock.BindString(0, map, true);
        g_SaveLock.BindString(1, g_PreviousHibernateValue, true);
        if (!SQL_Execute(g_SaveLock))
        {
            LogDatabaseError(g_SaveLock, "save");
            ReplyToCommand(client, "[Fix Map] 无法保存章节锁定，请查看 SourceMod 日志。");
            return Plugin_Handled;
        }
        ApplyLock(map);
        ReplyToCommand(client, "[Fix Map] 已锁定章节 %s。", g_LockedMap);
    }
    else if (StrEqual(option, "stop", false))
    {
        if (!SQL_FastQuery(g_LockDatabase, "DELETE FROM map_lock WHERE id = 1"))
        {
            LogDatabaseError(g_LockDatabase, "clear");
            ReplyToCommand(client, "[Fix Map] 无法清除章节锁定，请查看 SourceMod 日志。");
            return Plugin_Handled;
        }
        if (g_LockedMap[0] == '\0' && SQL_GetAffectedRows(g_LockDatabase) == 0)
        {
            ReplyToCommand(client, "[Fix Map] 当前没有锁定章节。");
        }
        else
        {
            ReleaseLock();
            ReplyToCommand(client, "[Fix Map] 已解除章节锁定。");
        }
    }
    else
    {
        ReplyToCommand(client, "[Fix Map] 用法 sm_fix this 或 sm_fix stop");
    }

    return Plugin_Handled;
}

bool IsSafeMapName(const char[] map)
{
    return StrContains(map, "\"") == -1 && StrContains(map, "\n") == -1 && StrContains(map, "\r") == -1;
}

void ApplyLock(const char[] map)
{
    if (!StrEqual(map, g_LockedMap, false))
    {
        delete g_ReloadTimer;
        strcopy(g_LockedMap, sizeof(g_LockedMap), map);
    }
    g_HibernateWhenEmpty.BoolValue = false;
}

void RestoreSavedLock()
{
    DBResultSet result = SQL_Query(g_LockDatabase, "SELECT map, hibernate FROM map_lock WHERE id = 1");
    if (result == null)
    {
        LogDatabaseError(g_LockDatabase, "read");
        return;
    }
    char map[PLATFORM_MAX_PATH];
    bool found = result.FetchRow();
    if (found)
    {
        result.FetchString(0, map, sizeof(map));
        result.FetchString(1, g_PreviousHibernateValue, sizeof(g_PreviousHibernateValue));
    }
    delete result;
    if (!found)
    {
        return;
    }
    if (map[0] == '\0' || !IsSafeMapName(map) || !IsMapValid(map))
    {
        LogError("Saved chapter lock points to an unavailable map: %s", map);
        return;
    }

    ApplyLock(map);
    LogMessage("Restored saved chapter lock for %s.", g_LockedMap);
}

void LogDatabaseError(Handle handle, const char[] operation)
{
    char error[256];
    SQL_GetError(handle, error, sizeof(error));
    LogError("Could not %s the saved chapter lock: %s", operation, error);
}

public Action OnMapCommand(int client, const char[] command, int args)
{
    if (g_LockedMap[0] == '\0' || args == 0)
    {
        return Plugin_Continue;
    }

    char map[PLATFORM_MAX_PATH];
    GetCmdArg(1, map, sizeof(map));
    if (StrEqual(map, g_LockedMap, false))
    {
        return Plugin_Continue;
    }

    if (client == 0 || (IsClientInGame(client) && CheckCommandAccess(client, "sm_fix", ADMFLAG_CHANGEMAP)))
    {
        ReplyToCommand(client, "[Fix Map] 当前锁定在 %s。用 sm_fix stop 解锁后再换图。", g_LockedMap);
    }
    return Plugin_Handled;
}

public void OnHibernateChanged(ConVar convar, const char[] oldValue, const char[] newValue)
{
    if (g_LockedMap[0] != '\0' && convar.BoolValue)
    {
        convar.BoolValue = false;
    }
}

public void Event_ChapterFinished(Event event, const char[] name, bool dontBroadcast)
{
    if (g_LockedMap[0] != '\0')
    {
        // Leave time for the rescue cinematic before reloading a finale.
        ScheduleChapterReload(StrEqual(name, "finale_win") ? FINALE_RELOAD_DELAY : CHAPTER_RELOAD_DELAY);
    }
}

public MRESReturn OnChapterTransition(int entity, DHookParam params)
{
    if (g_LockedMap[0] == '\0')
    {
        return MRES_Ignored;
    }

    // Stop the checkpoint transition before it saves the team for another map.
    ScheduleChapterReload(CHAPTER_RELOAD_DELAY);
    return MRES_Supercede;
}

void ScheduleChapterReload(float delay)
{
    if (g_ReloadTimer == null)
    {
        g_ReloadTimer = CreateTimer(delay, Timer_ReloadChapter, _, TIMER_FLAG_NO_MAPCHANGE);
    }
}

public void OnMapStart()
{
    if (g_LockedMap[0] == '\0')
    {
        // Restore before an empty server can hibernate and stall the reload timer.
        RestoreSavedLock();
    }
    if (g_LockedMap[0] == '\0')
    {
        return;
    }

    char map[PLATFORM_MAX_PATH];
    GetCurrentMap(map, sizeof(map));
    if (!StrEqual(map, g_LockedMap, false))
    {
        // Cover engine and plugin map changes that bypass console command listeners.
        ScheduleChapterReload(CHAPTER_RELOAD_DELAY);
    }
}

public Action Timer_ReloadChapter(Handle timer)
{
    g_ReloadTimer = null;
    // The console command also reloads the same chapter on an empty L4D2 server.
    ServerCommand("changelevel \"%s\"", g_LockedMap);
    return Plugin_Stop;
}

public void OnMapEnd()
{
    delete g_ReloadTimer;
    for (int client = 1; client < sizeof(g_ChatHintTimers); client++)
    {
        delete g_ChatHintTimers[client];
    }
}

public void OnPluginEnd()
{
    ReleaseLock();
    delete g_SaveLock;
    delete g_LockDatabase;
}

void ReleaseLock()
{
    if (g_LockedMap[0] == '\0')
    {
        return;
    }
    g_LockedMap[0] = '\0';
    delete g_ReloadTimer;
    g_HibernateWhenEmpty.SetString(g_PreviousHibernateValue);
}
