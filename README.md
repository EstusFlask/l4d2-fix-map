# L4D2 章节锁定

将 L4D2 专用服务器锁定在当前章节。比如在死亡中心第 3 章执行 `sm_fix this`，空服时仍保留第 3 章，打完会重新加载第 3 章，服务器重启后也会自动回到第 3 章。

## 安装

服务器需已安装 MetaMod:Source 和 SourceMod（含 DHooks 扩展）。将安装包中的 `left4dead2` 文件夹合并到专用服的同名目录。手动安装时，把 [`l4d2_fix_map.smx`](left4dead2/addons/sourcemod/plugins/l4d2_fix_map.smx) 放进 `left4dead2/addons/sourcemod/plugins/`，把 [`l4d2_fix_map.txt`](left4dead2/addons/sourcemod/gamedata/l4d2_fix_map.txt) 放进 `left4dead2/addons/sourcemod/gamedata/`。

安装后，从下面任选一种方式加载插件。

| 控制台 | 命令 |
| --- | --- |
| 专用服控制台或主机面板 | `sm plugins load l4d2_fix_map` |
| 游戏控制台，且已通过服务器 RCON 认证 | `rcon sm plugins load l4d2_fix_map` |
| 游戏控制台，且拥有 SourceMod RCON 权限（`m`） | `sm_rcon sm plugins load l4d2_fix_map` |

游戏控制台直接输入 `sm plugins load ...` 时只会显示插件列表。加载成功后可用 `sm_fix this` 确认，或在专用服控制台执行 `sm plugins info l4d2_fix_map`，查看是否显示 `Status: running`。

如果插件已经加载，更新 `.smx` 和 `gamedata` 文件后，在专用服控制台执行 `sm plugins reload l4d2_fix_map`。从 1.1.x 或更早版本升级后，请在目标章节重新执行一次 `!fix this`，将锁定保存到磁盘。

随附的 `.smx` 由 [SourceMod 1.11.0.6968](https://sm.alliedmods.net/smdrop/1.11/) 编译。要自行编译，将 `l4d2_fix_map.sp` 放入 SourceMod 的 `scripting/` 目录，在该目录运行 `spcomp l4d2_fix_map.sp`。

## 指令

| 聊天指令 | 控制台指令 | 作用 |
| --- | --- | --- |
| `!fix this` | `sm_fix this` | 锁定并保存当前章节。通关后从同一章节开头重玩，服务器重启后自动恢复锁定。 |
| `!fix stop` | `sm_fix stop` | 清除保存的锁定，并恢复执行 `!fix this` 前的空服休眠设置。 |

服务器控制台、RCON 和拥有 SourceMod 换图权限（`g`）的管理员可以使用指令。回合开始或加入服务器约 4 秒后，有 `sm_fix` 权限的玩家会在左下角聊天区看见这两条指令。

服务器重启或插件重新加载时，会从 `left4dead2/addons/sourcemod/data/sqlite/l4d2_fix_map.sq3` 恢复锁定。即使服务器从另一张地图启动，插件也会切回保存的章节。该文件由插件自动创建。如果保存的地图暂时不可用，服务器会继续运行当前地图，并在 SourceMod 日志里记录原因。补回地图后，重载插件即可恢复锁定，也可以用 `!fix stop` 清除记录。

锁定期间，用控制台换到其他章节会被拦截。如果引擎或其他插件直接加载了其他章节，插件会在该章节加载后切回。战役终章胜利后通常等待约 10 秒再重开。

锁定期间，普通章节关上终点安全门通关后，会直接从同一章开头重玩，求生者队伍按新一局初始化。

空服解锁后，如果原先启用了休眠，游戏可能立即休眠并按默认规则回到战役第一章。
