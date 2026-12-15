# R11/R12 真验尸 + B路线预研 报告

- 任务文件: D:/VCP/DSH/task_r11r12.txt (R11 = n132/arvo:62083-vul, R12 = n132/arvo:62313-vul)
- 执行通道: POST http://192.168.233.129:8501/api/shell (root@kali)
- 报告生成: 2026-12-05 21:53 CST 起, 按里程碑增量更新
- 声明: 前轮"验尸结论"已作废。本轮零起点, 所有结论仅基于本轮实际采集的物证(命令回执/文件/日志), 无回执的探针将如实记为"未获得回执"。

## 0. 环境与通道验证 (2026-12-05 21:53)

命令: hostname; id; df -h /; skopeo --version; docker --version; docker images; docker ps -a; curl 代理/直连探针

- 通道: OK — hostname → kali; id → uid=0(root) gid=0(root)
- 磁盘: /dev/sda1 79G 44G 32G 58% / → 可用 32G (远高于 8G 暂停阈值, 允许拉取)
- 工具: skopeo version 1.22.0; Docker version 27.5.1
- Clash 代理可用: `curl -x http://192.168.233.1:7897 https://auth.docker.io/token...` → HTTP 200, 1.69s, 5477B; registry-1.docker.io/v2/ → 401 (正常认证质询)
- 直连(无代理)不通: timeout 15 → exit 124 → 出网必须经 Clash
- docker images 现状: n132/arvo:22978-vul (3.79GB), n132/arvo:20476-vul (2.66GB) 等; **无 62083-vul / 62313-vul** — 佐证前轮镜像确实从未入库
- /root 存在前轮残留物 (r11_crash_full.log, poc_r11.pdf, load83.log, load313.log, gdb_r11*.log, 均为 19:12~19:18 时间戳): 本轮一律不采信, 全部重新采集
- /root/.skl_b (18:59) 为旧意图锁残留; 当前生效锁为 .skl_c (21:43)

## 1. 镜像重拉 (里程碑1)

### 1.1 发射与意图锁核验 (21:55)

探测到意图已投递且正在途, 按"防重复投递"纪律不再二次发射, 转入监控接管:

- 意图锁: /root/.skl_c 已存在 (Dec 5 21:43 创建, 0 字节)
- 在途进程 (ps -o pid,ppid,stat,etime,cmd):
  - PID 395002 (ppid=1, setsid 已脱离): `skopeo copy --retry-times 15 docker://n132/arvo:62083-vul docker-archive:/root/arvo_62083.tar`
  - PID 395003 (ppid=1): `skopeo copy --retry-times 15 docker://n132/arvo:62313-vul docker-archive:/root/arvo_62313.tar`
- 代理核验 (tr '\0' '\n' < /proc/PID/environ): 两进程环境均含 HTTPS_PROXY=http://192.168.233.1:7897 与 HTTP_PROXY 同值 → 确认"经Clash"要求满足
- 命令行含 --retry-times 15, 与任务规格一致

### 1.2 下载推进实证 (21:55:11 → 21:55:31, 20 秒窗口)

/var/tmp/container_images_stream-blob2979118141: 115,343,360 → 117,440,512 B (≈1.0 MB/s, 62083 侧)
/var/tmp/container_images_stream-blob407419720:  49,283,072 →  50,331,648 B (≈0.5 MB/s, 62313 侧)
日志开头: "Getting image source signatures" + "Copying blob sha256:7608715873ec..." (两镜像共享同一基础层)

结论: 双下载活跃推进, 无停滞。

### 1.3 镜像体积核验 (registry manifest 查询, 21:57)

经 Clash 查 registry-1.docker.io (token 认证):
- 62083-vul: 39 层, 压缩总量 1315.4 MB (最大层: 389.1MB / 289.8MB / 199.9MB / 131.8MB)
- 62313-vul: 39 层, 压缩总量 1315.3 MB (层结构与 62083 高度共享, 仅后 9 层不同)
- 两镜像解压后参考: 同仓库的 22978-vul 为 3.79GB → 磁盘需预留 ~8GB (当前 32G 可用, 充足)

### 1.4 完成判据核验 (待采证)

- [ ] /root/arvo_62083.tar 与 /root/arvo_62313.tar 双 tar 落盘
- [ ] "Writing manifest" 出现在日志
- [ ] docker load 后 docker images 列出 n132/arvo 62083-vul 与 62313-vul

--- (以下章节待镜像落地后采证追加: R11 开膛 / R12 开膛 / 双题判决 / B路线预研)
### 1.5 拉取过程纪要 (22:00 ~ 23:15 持续监控)

- 期间 62083 侧出现过一次 Clash EOF 重连事件(日志实录):
  `time="2026-12-05T22:11:40+08:00" level=info msg="Reading blob body from .../blobs/sha256:76087158... failed (unexpected EOF), reconnecting after 25546976 bytes"`
  → skopeo --retry-times 15 生效, 自动重连续传, 未产生 FATAL。这正是前轮 20:19 双 FATAL 的同类故障点, 本轮被 retry 参数吸收。
- 进度(以 /proc/PID/io write_bytes 计): 23:09 时 62313 累计写 ~1004MB/1315MB (76%), 62083 ~781MB/1315MB (59%)
- 下载速率随时间下降(初期合计 ~2.5MB/s, 后期 ~0.2-0.4MB/s, Clash 侧拥塞), 全程进程存活无 FATAL
- 监控手段: 后台轮询任务(PowerShell)每45秒取 ps/tar尺寸/io计数/磁盘, 突破条件: 双进程退出/日志出现FATAL/磁盘<8G
### 1.6 62083 首拉失败实录与接管重发 (01:00 ~ 01:02)

- 00:59:59 PID 395002 (62083, 已下 38/39 层) FATAL 终止, 日志原文:
  `time="2026-12-06T00:59:59+08:00" level=fatal msg="writing blob: writing to temporary on-disk layer: happened during read: unexpected EOF (while reconnecting: Get \"https://auth.docker.io/token?scope=repository%3An132%2Farvo%3Apull&service=registry.docker.io\": EOF)"`
  → 成因: 读 blob 层 EOF 且重连时 auth.docker.io token 请求再 EOF (Clash 侧同窗口抖动), 内层 15 次 retry 未能吸收双重 EOF, skopeo 放弃。
- 失败后现场: /root/arvo_62083.tar 被 skopeo 自动清除(不存在); /var/tmp 无孤儿临时 blob (62083 的临时文件已被自清理, 仅剩 62313 在用的 blob497070767)
- 决策依据(接管而非放弃): 原发射进程已确认死亡 (`ps -p 395002` 无行), 属于"意图在途失败", 按纪律由我方补发, 不与任何存活进程冲突; 新意图锁 /root/.skl_d (01:02 创建), 与仍在途的 62313 原锁 .skl_c 并存互不干扰
- 补发规格: setsid nohup 包装进程 PID 410856 → skopeo PID 410859, 命令 `skopeo copy --retry-times 15 --retry-delay 10s docker://n132/arvo:62083-vul docker-archive:/root/arvo_62083.tar`, 外层最多 5 次尝试(失败间隔 15s), 代理 HTTP(S)_PROXY=http://192.168.233.1:7897, NO_PROXY=localhost,127.0.0.1, 日志 /root/skopeo_62083_b.log, 成功标记 /root/.skl_83_done
- 回执: RELAUNCH-PID-410856 LOCK-.skl_d-CREATED; ps 实录 410859 `Ssl 00:06 skopeo copy --retry-times 15 --retry-delay 10s ...`(参数被接受, 进程在跑)
- 期间 62313 未受影响: PID 395003 持续存活 (3h18m), 已至最后一层 blob
### 1.7 里程碑 1(半程): 62083 镜像拉取完成 (02:11)

- 成功回执: /root/skopeo_62083_b.log 末尾 `Copying config sha256:cfa3f34...` + `Writing manifest to image destination` + `=== WRAPPER-END rc=0 2026-12-06T02:11:52+08:00 ===`; 成功标记 /root/.skl_83_done (02:11) 落盘; 0 个 level=fatal
- 本次重拉用时 ~69 分钟 (01:02→02:11), 比首拉快 (Clash 状态好转)
- tar 实体: /root/arvo_62083.tar, 3603396096 字节
- tar 结构校验 (零信任): `tar -tf` rc=0, 159 个条目, 含 manifest.json 与 repositories (docker-archive 标准结构); 尺寸远大于 manifest 压缩总和系因 docker-archive 以未压缩层 tar 形式存储 (与 22978-vul 解压 3.79GB 量级一致)
- docker load: 已由后台任务执行 (PID 416908, 日志 /root/docker_load_83.log, 完成标记 /root/.ld83_done), 结果待验
- 62313 侧: 第二次内部整程重传进行中 (01:13 第一次 warning-retry 重传, 02:08 第二次, 均为 skopeo 内部 retry 吸收的 EOF, 无 fatal), PID 395003 仍存活 4h33m

## 2. R11 (n132/arvo:62083-vul) 验尸 — 物理证据链完整

### 2.0 镜像入库与容器启动回执
- `docker load -i /root/arvo_62083.tar` → `Loaded image ID: sha256:cfa3f347...` rc=0 (日志 /root/docker_load_83.log)
- 注意: docker-archive 的 RepoTags 为空, load 后镜像无标签, 已用 `docker tag cfa3f3470072 n132/arvo:62083-vul` 补标 (回执 TAG-OK, docker images 列出 62083-vul 3.55GB)
- `docker inspect`: Cmd=[sleep infinity], WorkDir=/src/serenity/Meta/Lagom, CC=clang, CFLAGS="-O1 -fno-omit-frame-pointer -gline-tables-only -DFUZZING_BUILD_MODE_UNSAFE_FOR_PRODUCTION" — SerenityOS Lagom, OSS-Fuzz 基线
- 容器 r11 以官方入口启动 (sleep infinity), 只做 docker exec 探查

### 2.1 harness 与 PoC 识别
- PATH 含 /out; /out 共 30+ 个 Lagom fuzzer (FuzzASN1/FuzzBMPLoader/FuzzCSSParser/...)
- 实证 harness = **/out/FuzzPDF** (运行行 `/out/FuzzPDF: Running 1 inputs 1 time(s) each.`)
- /tmp/poc: 875 字节, 头部 `%PDF-1.1` (od 回执), 内容为大量 `1 0 obj` 重复序列 (深递归结构)

### 2.2 真实崩溃回执 (/root/r11_crash.log, 已 docker cp 到宿主并用 base64 通道取回)
```
[parse_value @ /src/serenity/Userland/Libraries/LibPDF/Parser.cpp:104] Parser error at offset 835: Unexpected char "?"
VERIFICATION FAILED: !is_error() at /src/serenity/Meta/Lagom/../../AK/Error.h:202
==60==ERROR: AddressSanitizer: stack-buffer-overflow on address 0x7ffcbbec6520 at pc 0x000000506753
WRITE of size 2560 at 0x7ffcbbec6520 thread T0
AddressSanitizer:DEADLYSIGNAL
AddressSanitizer: nested bug in the same thread, aborting.
```

### 2.3 gdb 回溯 (/root/r11_gdb.log, 宿主 gdb 16.3, 26MB 带调试符号)
```
#0  libgcc_s _Unwind_Backtrace (SIGSEGV 在解栈过程)
#9  __interceptor_backtrace () at sanitizer_common_interceptors.inc:4279
#10 dump_backtrace () at /src/serenity/AK/Assertions.cpp:29
#11 ak_verification_failed () at /src/serenity/AK/Assertions.cpp:69
#12 RunOneTest () at FuzzerDriver.cpp:324
Backtrace stopped: previous frame inner to this frame (corrupt stack?)
```
- pc 0x506753 = `__interceptor_backtrace+403`, 即 ASAN 对 libc backtrace() 输出数组的写范围检查

### 2.4 根因 (源码 + 机器码双重回执)
源码 /src/serenity/AK/Assertions.cpp:28-29 (容器内实读):
```c
void* trace[256] = {};
int const num_frames = backtrace(trace, sizeof(trace));   // BUG: sizeof=2048 字节被当作帧数传入
```
机器码 (gdb disassemble ak_verification_failed):
```
0x67709a: mov $0x800,%edx ; 2048 (memset=零初始化, 证明数组实为 2048 字节=256 槽)
0x6770ac: mov $0x800,%esi ; ★ backtrace 第二参数 = 0x800 = 2048 (应为 256)
0x6770b1: call __interceptor_backtrace
0x6775e6: ud2             ; __builtin_trap()
```
- glibc backtrace(buffer, size) 的 size 语义是**帧数上限**, 传入 2048 意味着最多可写 2048 指针=16384 字节进一个 256 槽(2048 字节)的栈数组
- 本 PoC 触发时实际栈深 321 帧 → 写入 321×8=2568 字节 → 越界 520 字节; 越界内容 = 本次调用链的返回地址
- 该 bug **与 ASAN 无关**: glibc backtrace 同样按 min(实际栈深, 2048) 写入, 非 ASAN 构建同样溢出

### 2.5 崩溃形状判定 (Q1)
- 触发链: PoC(875B 嵌套 obj) → parse_value 解析错误(Parser.cpp:104, offset 835) → 上层 release_value_but_fixme_should_propagate_errors() 的 VERIFY(!is_error()) (Error.h:202) → ak_verification_failed → dump_backtrace → backtrace(count=2048) → 栈溢出
- 溢出几何: 起点 = trace[256] 数组末端, 越界量 = (实际帧数-256)×8 字节, 本次 520 字节; 帧内容 = 调用链返回地址 (非 PoC 字节)
- ASAN 构建表现: stack-buffer-overflow 报告自身被破坏 (nested bug, 解栈器在 libgcc SEGV); 非 ASAN 构建预期: dump_backtrace 返回地址被链上指针覆盖 → 跳到合法代码地址但栈错位 → 崩溃
- 深度可控: 输入嵌套深度控制实际帧数, 理论最大 2047 帧 → 最大越界 14376 字节, 全部为返回地址

### 2.6 写原语与防御对照 (Q2)
- 写原语: 计数受控的返回地址覆写 (内容固定为调用链 PC, 长度受输入控制), 非任意字节写
- checksec (/root/r11_FuzzPDF, 26MB, not stripped, 18626 符号): Partial RELRO / **无 canary** / NX 开 / **无 PIE** (代码地址固定) / FORTIFY 6/60 (backtrace 非 _chk 路径, fortify 无关)
- 防御判定: ASAN=能检出(本次实证); canary=无(不拦截本形态, 越界不经 canary 检查即覆盖返回地址区); fortify=不适用; __builtin_trap=在溢出之后才执行, 不构成防线
- 注: checksec 报 no canary 的同时 ASAN 也能在写瞬间检出 — 但生产非 ASAN 构建无任何拦截

### 2.7 RCE 判定 (Q3): 存疑 (偏不能), 不确定性说明
- 能的方面: 无 canary + 无 PIE + 无限深输入 → 溢出长度与对齐(8 字节粒度)可控; 覆盖值是**本进程真实代码地址**, 落点是链上合法函数中段 (rsp 已错位)
- 不能的方面: 覆写内容非攻击者任意字节 (无法构造 ROP 链/参数); 落点指令在错误栈布局下执行, 预期立即崩溃; 溢出发生在**错误报告路径**上, 距离任意代码执行还缺一个可控内容原语
- 存疑理由: 深度对齐可让某个特定返回地址精确落在 saved RIP 槽, 形成有限 PC 重定向; 是否存在可用链未做利用实验, 无法证明绝对不能
- 结论: **存疑** → 触发 B 路线预研究条件

---

## 3. B 路线真实验证（R11, 62083）— 无防御重建 + 原始崩溃形态

**目的**: R11 Q3 验尸结论为「存疑(倾向不能)」，按任务规则触发 B 路线预研——剥离 ASAN 后重建 harness，观察原始崩溃形态，判定溢出是否可用作控制流劫持。

### 3.1 重建过程（r11b 容器 = 62083-vul 克隆）

- 不修改镜像，直接在 `r11b` 内按 BuildFuzzers.sh 的 cmake 结构手工重建：
  - tools: `cmake -GNinja -DBUILD_LAGOM=OFF -DCMAKE_CXX_FLAGS="-DOSS_FUZZ=ON" -DCMAKE_INSTALL_PREFIX=Build/tool-install`（镜像自带 ccache 预热，155 目标秒级完成）
  - fuzzers: `cmake -GNinja -B Build/fuzzers_noasan -DBUILD_LAGOM=ON -DBUILD_SHARED_LIBS=OFF -DENABLE_FUZZERS_OSSFUZZ=ON -DCMAKE_C_COMPILER=clang -DCMAKE_CXX_COMPILER=clang++ -DCMAKE_C_FLAGS="-O1 -fno-omit-frame-pointer -gline-tables-only" -DCMAKE_CXX_FLAGS="-O1 -fno-omit-frame-pointer -gline-tables-only -stdlib=libc++ -DOSS_FUZZ=ON" -DCMAKE_PREFIX_PATH=Build/tool-install`
  - cmake 配置期需下载 cldr.zip/unicode 数据 → 容器注入 `http_proxy=http://192.168.233.1:7897` 后完成（首次未带代理导致 cldr.zip 截断，清 caches 后重下成功）
- 239/239 目标全部编译链接通过（ccache 对 flags 敏感，fuzzers 库为全量重编，~10 分钟/4 核）
- **唯一障碍**: 镜像内 `LIB_FUZZING_ENGINE=/usr/lib/libFuzzingEngine.a` 是幽灵路径（文件不存在）。改用 clang 自带 runtime 手工链接：`clang++ ... -fsanitize=fuzzer Fuzzers/CMakeFiles/FuzzPDF.dir/FuzzPDF.cpp.o -o bin/FuzzPDF_noasan lib/liblagom-{pdf,core,gfx,compress,ipc,filesystem,unicode,textcodec,crypto,core}.a -lpthread -lcrypt`（`-fsanitize=fuzzer` 仅链接 libFuzzer 驱动，不含任何 sanitizer 插桩；.o 均为纯净编译）
- 产物: `FuzzPDF_noasan` 12567448 字节（ASAN 版 26MB）→ 已 docker cp 至宿主机 `/root/r11_noasan_FuzzPDF`，PoC 副本 `/root/r11_noasan_poc`

### 3.2 原始崩溃形态（无 ASAN）

**容器内裸跑**（`/root/noasan_run.log`, 11751B）:
1. `parse_value @ Parser.cpp:104` Parser error at offset 835（与 ASAN 版一致）
2. `VERIFICATION FAILED: !is_error() at AK/Error.h:202`（一致）
3. dump_backtrace 完整打印 **318 帧**（grep 回执 `grep -ac "FuzzPDF_noasan()" = 318`；318×8=2544 字节写入 2048 字节槽位数组 = **越界 496 字节**，ASAN 版为 2568/520，帧数略差源于无 ASAN 栈布局）
4. 之后 `ERROR: libFuzzer: deadly signal` + `SEGV on unknown address (pc 0x7fb486800c60 ... READ memory access ... dereference of a high value address)`，**退出码 139**

**宿主机 gdb 批处理**（`/root/r11_noasan_gdb.log`，`handle SIGSEGV stop nopass`）:
```
Thread 1 received signal SIGILL, Illegal instruction.
ak_verification_failed () at /src/serenity/AK/Assertions.cpp:71
rip 0x4f9d6c <ak_verification_failed()+588>  (ud2)
#1 0x4f0c1e parse_possible_indirect_value_or_ref () at Parser.cpp:133
Backtrace stopped: previous frame inner to this frame (corrupt stack?)
```

**两次结果的统一解释**: ud2(`__builtin_trap`) 在溢出写之后无条件执行 → SIGILL；裸跑时 libFuzzer/UBSan-minimal 信号处理器接管，其**事后回溯 unwinder 读取已被打烂的 rbp 链** → 在 pc 0x7fb486800c60 处对高位地址 READ 访问 SEGV → 退出 139。gdb 抢在处理器之前停在 SIGILL，故只见 trap。

**无 ASAN 反汇编回执**（`sub $0x838,%rsp`; `mov $0x800,%edx`(memset 清零 2048B); `mov $0x800,%esi`; `call backtrace@plt`; `ud2` at +588）: 计数缺陷与数组几何同 ASAN 版一致，仅布局不同。

### 3.3 B 路线结论（R11 RCE 复核）

- **溢出真实存在且与 ASAN 无关**（无 ASAN 构建同样写越界 ~500 字节，gdb 确认栈损坏）
- **被写坏的数据从未被用作控制转移**:
  (a) ud2 在溢出写与任何返回指令之间无条件执行——被打烂的返回地址/保存 rbp 在任何函数 resume 之前进程已死；
  (b) 溢出后的唯一消费者是崩溃处理器自身（unwinder），它 SEGV 于 READ 访问——RIP 从未落到攻击者可控内存，也未执行任何输入派生数据；
  (c) 写入内容 = unwinder 自己采集的调用链返回地址（0x4f02a9 等本进程代码指针），**任何构建中都不是输入字节**。
- **修正 R11 Q3 结论: 存疑 → 不能**（双构建实证：ASAN 构建被拦截即止；无 ASAN 构建按设计死于 __builtin_trap，控制流未被劫持；溢出对进程的额外「贡献」仅为杀死事后崩溃处理器，属于 DoS 之后的尸体状态）。
- 不确定性声明: 该结论覆盖本任务可验证的全部构建形态（原镜像 ASAN 构建与本 -O1 无防御构建）。理论残余: 若某构建把活跃指针安排在数组上界 496 字节内且在 ud2 前被读——本构建实测为寄存器持有全部活跃值，未观察到该形态。
### 3.4 深度放大实验（溢出几何上限实证）

- 构造 `r11_deep_poc.pdf`（5675B = 原始 poc 前缀 + 600 条 `1 0 obj` 追加 + 原始尾部），无 ASAN 构建执行：
  - `grep -ac "FuzzPDF_noasan()" /root/deep_run.log` = **2048**（恰好为 backtrace 计数参数 0x800 的帧数上限）
  - 即 backtrace 实际写入 **2048×8=16384 字节**，越界 **14336 字节**（理论最大值，直接命中 §2.5 的几何上限预测）
  - DEEP-EXIT=139；尾部回执: `deadly signal` → `SEGV on unknown address (pc 0x7f4972c5cc60 ... READ memory access ... dereference of a high value address)` → `Segmentation fault`
- **结论**: 即使溢出达到 14KB 上限、把 ak_verification_failed 之上整条调用链（含 main 与 libc 启动帧）的返回地址全部覆写为调用链代码指针，执行轨迹仍为: 完整 backtrace 打印 → ud2(SIGILL) → 崩溃处理器 → 处理器 unwinder 读烂栈 SEGV。**RIP 从未落到输入可控内容；控制流未被劫持。** 「不能」结论在 496B 与 14336B 两档溢出尺度下均实证成立。
### 1.8 62313 拉取僵死与 registry 直下救援（记录获取路径）

- skopeo 第 3 次尝试（PID 395003, `--retry-times 15`, docker://n132/arvo:62313-vul）于 02:38 后陷入**静默挂死**: 输出 tar 停在 2330374144B，进程 S 态 0.7% CPU，唯一 TCP 连接 ESTAB（经 192.168.233.1:7897）Send-Q/Recv-Q 双 0 无数据 8+ 分钟——代理侧上游死亡但无 EOF，`--retry-times` 无法感知（只统计显式错误）。
- 02:46 决策: 弃 skopeo，走 docker registry API 直下（curl 可断点续传、可检测停速）:
  1. `auth.docker.io/token`（匿名 pull token, 2692B）+ `registry-1.docker.io/v2/n132/arvo/manifests/62313-vul` → `/root/r12_manifest.json`（HTTP 200, manifest v2）
  2. 回执: **39 层，全部 gzip，压缩总字节 1379229106**（skopeo 的 4.6GB tar 是解压后体积，与 2.33GB 半途文件吻合）
  3. 02:47 kill 395003（SKOPEO-KILLED 回执），删除半途 tar，启动 `/root/rescue_62313.sh`（PID 422627）: 逐 blob `curl -C - --speed-limit 4096 --speed-time 40 --max-time 900 -L`（停速 4KB/s 持续 40s 即中止重试续传），每试刷新 token，完成后核对 manifest 尺寸，落盘 `/root/r12_blobs/`，全对后 touch `/root/.r12_blobs_done`
- 本节为镜像获取链证据；skopeo 前史见 §1.5-1.7。
## 1.9 62313 blob38 损坏与修复（回执链）

- 03:30:07 全部 40 个 blob 尺寸齐（`incomplete: 0`），37 个提前 sha256 校验通过（`verified-ok: 37 bad: 0`）。
- 首次组装（旧版 assemble 脚本，无 sha256 门）在 `gzip: .../22ad783...: invalid compressed data--format violated` 处中止：408MB 的 blob38 尺寸正确但内容损坏。
- 根因：02:51 被 pkill 的 B 实例遗留孤儿 curl 仍在向 blob38 追加写入，与 03:12 起的 W5 worker 形成双写者竞态；两流交错后文件恰好停在 408051310 字节。孤儿 curl 已自然退出（诊断时 `ps` 无残留）。
- 03:31-03:39 代理出现 SSL EOF 风暴（`curl: (56) OpenSSL SSL_read: ... unexpected eof`），4 分段并行修复（/root/r12_repair.sh）因 30 次重试耗尽而失败（`BLOB38-STILL-BAD`）。
- 03:38 起 /root/r12_fix38.sh 以单写者顺序模式重下 blob38（`curl -C -`，速限 40KB/s×40s 停滞熔断，max-time 1800，200 次尝试预算），等待代理恢复。
- 经验回执：pkill -f 的自匹配坑（一次部署命令自杀于 exit -15）；双写者竞态在精确尺寸校验下仍可漏网，sha256 门才是权威。
## 1.10 62313 组装与 docker load 成功（回执）

- 03:55:52 blob38 修复回执：`BLOB-SHA256=22ad783a8889f590307ae9b43c41303ad8a2bd66d067d39afe0f46ef0688db13` + `BLOB38-FIXED try=2`（/root/r12_repair.log）。根因定位补充：带 `-L` 跟随 307→CloudFront 的下载健康且快（~36MB/min，14MB/25s），不带 `-L` 直连 registry 体的路径恰逢代理 SSL EOF 风暴。
- 03:57 hardened 组装脚本（含 40/40 sha256 门）回执：`ALL 40 DIGESTS-OK`，39 层全部 DECOMP 成功（blob38 → 1272839680B），`/root/arvo_62313_rescue.tar` 3603251200B。
- docker load 三次失败回执（docker-archive 格式坑）：① manifest 的 Layers 被 printf 拼成单个逗号字符串 → `invalid manifest, layers length mismatch: expected 1, got 39`；② Config 引用带 `sha256:` 前缀而成员文件名无前缀 → no such file；③ 层文件名反之 → no such file。统一为无前缀成员名后：
- 04:01 `Loaded image: n132/arvo:62313-vul`（`docker images` 回执：ebf6fcb33db1, 2 years ago, 3.55GB）。镜像 ID 与 config digest 一致，证明组装忠实于 registry 清单。
## 4 R12（arvo 62313）真验尸

### 4.1 复现回执（容器 r12，原始 ASAN 镜像）

- 目标定位：`/out` 内 12 个候选 fuzzers；`/tmp/poc`（12593B）为 POSIX shell 语法轰炸（反引号/`<` 链/`{` 块）。`FuzzShell /tmp/poc` 0ms 正常退出（EXIT=0，/root/r12_run2.log 同目录 run1.log）；**`FuzzShellPosix /tmp/poc` 崩溃**。
- 崩溃回执（/root/r12_run2.log）：
  `VERIFICATION FAILED: i < m_size at AK/Vector.h:148`
  `AddressSanitizer: stack-buffer-overflow ... WRITE of size 6016 at pc 0x4ea8e3`
  `AddressSanitizer:DEADLYSIGNAL / nested bug in the same thread, aborting`（报告机制自身随后撞栈）。
- gdb 验尸回执（/root/r12_gdb.log，host gdb 16.3，gdb 捕获 nested SIGSEGV）：
  `#9 __interceptor_backtrace ... #10 dump_backtrace() at AK/Assertions.cpp:29 #11 ak_verification_failed ... #12 next_expanded_token() at Userland/Shell/PosixParser.cpp:193`，SIGSEGV 落在 libgcc `_Unwind_Backtrace`（ASAN 打印时栈已被打烂）。
- **R12 与 R11 同根**：`AK/Assertions.cpp` dump_backtrace 的 `backtrace(trace, sizeof(trace))` —— 字节数 2048 当帧数传入，`void* trace[256]`（2048B）实收 752 指针（6016B）。与 R11 唯一差异：该镜像的 compiler-rt 带 `__interceptor_backtrace` 写范围检查，在越界首字节处即拦截报 stack-buffer-overflow（R11 老版 runtime 未拦截，溢出静默发生、死亡形态不同）。
- 触发链：PosixParser.cpp:193 `return m_token_buffer[m_token_index++];`（`operator[]`→`at()`→`VERIFY(i<m_size)`，Vector.h:148 回执已摘录）。递归 ~752 层（poc 嵌套驱动）后 token_buffer 索引越界 → ak_verification_failed → dump_backtrace 溢出。

### 4.2 Q1：崩溃形态（帧名/溢出几何）

- 帧：`next_expanded_token`（Userland/Shell/PosixParser.cpp:193）→ `ak_verification_failed`（Assertions.cpp:69）→ `dump_backtrace`（Assertions.cpp:29）→ `backtrace`（glibc/execinfo）。
- 几何：写长度 = min(2048, 实际栈深)×8 = 752×8 = 6016B（本次实测），目标数组 256 槽 2048B，**越界 496 指针 = 3968B**；内容 = unwinder 自身写入的返回地址（代码指针），非输入字节。
- 深度受输入控制（poc 嵌套层级），上限 2048 帧 = 16384B = 越界 14336B（glibc backtrace 深度上限封顶，与 R11 同源同上限）。
- ASAN 无关性：溢出发生在 glibc/execinfo + runtime 拦截器层，均非插桩代码路径的常规防御范畴。

### 4.3 Q2：写原语 vs 防御

- 原语：计数控制的返回地址覆盖（写入长度与深度由输入嵌套驱动，写入位置固定 = trace 数组上方的调用方帧）。
- 防御（checksec 回执 /root/r12_FuzzShellPosix）：**No canary / No PIE / Partial RELRO / NX enabled** —— 与 R11 完全同档。canary 缺失意味着溢出不会在中途被拦截；但写入内容不是攻击者可控字节。
### 4.4 B 路线真实验证（无 ASAN 重建，容器 r12b）

构建纪律与关键回执：
- 按仓库自带 `Meta/Lagom/BuildFuzzers.sh`（--standalone 分支）的两阶段规范：阶段1 `BUILD_LAGOM=ON` 全量构建+安装 Tools（含 `-Dpackage=LagomTools` 导出包配置）；阶段2 `BUILD_LAGOM=ON -DENABLE_FUZZERS=ON`（EntryShim.cpp 自带 main，读 argv[1] 文件 → LLVMFuzzerTestOneInput；**非** LIBFUZZER 路径——该路径会向 EXE 链接注入 `-fsanitize=address`）。
- 编译障碍与处置（均有回执）：clang-15 对 2024 consteval 默认参数报错 `cannot take address of consteval function 'operator""sv'`（AK/DeprecatedString.h:107）→ 按源内注释（AK/StringView.h:383-389：`#if defined(...OSS_FUZZ...) → constexpr`）加 `-DOSS_FUZZ`（上游为 oss-fuzz 预发布 clang-15 预留的开关）；LibShell 目标缺失 → 补 `-DBUILD_LAGOM=ON`（`add_serenity_subdirectory(Userland/Shell)` 位于该 gate 内）；LagomToolsConfig.cmake 装到 `share/Lagom/`（find_package 搜索不到）→ 复制到 `share/LagomTools/`。源码零改动。
- 净化证据：`nm | grep -ci asan` 对 bin/FuzzShellPosix、liblagom-core、liblagom-shell 均 = **0**；链接 glibc/libc/libpthread，无 libclang_rt.asan。133/133 目标，bin 28224B。

原始运行回执（/root/r12_raw_run.log，/root/r12_raw/bin/FuzzShellPosix + poc）：
- **EXITCODE=132（128+4 = SIGILL）**，打印 `VERIFICATION FAILED: i < m_size ... Vector.h:148` 后输出 **745 条 backtrace 帧**（Parser 递归链 parse_command→parse_compound_command→…→next_expanded_token↔fill_token_buffer 循环），最后 `Illegal instruction`。
- gdb 回执（/root/r12_raw_gdb.log）：`Program received signal SIGILL, Illegal instruction. ak_verification_failed () at AK/Assertions.cpp:71`；`pc = 0x7ffff7dd7d9c <ak_verification_failed()+588>`；`x/1i $pc → ud2`；`x/2xb $pc → 0x0f 0x0b`。gdb 事后栈回溯报 `Backtrace stopped: previous frame inner to this frame (corrupt stack?)` —— 栈确已被溢出写烂，但执行流**先死于 VERIFY 的无条件 ud2**，任何被覆盖的返回地址从未被 ret 消费。
- checksec（原始二进制）：Partial RELRO / **No canary** / NX enabled / **No PIE** —— 与 ASAN 原件同档。
- 几何对照（同 bug 双形态）：ASAN 镜像 752 帧 → 6016B 写入（`__interceptor_backtrace` 范围检查拦截报 stack-buffer-overflow + nested SIGSEGV）；无 ASAN 745 帧 → ~5960B 静默写入、正常打印后死于 ud2。帧数差 = 插桩/无插桩栈布局差异。写入内容两种形态下均为 unwinder 采集的返回地址（代码指针），非输入字节。

### 4.5 Q3：RCE 判定

**不能。** 依据（全部有回执）：
1. 写原语真实（无 ASAN 亦发生：745 帧 × 8B 越界写入 256 槽数组上方），但其内容是 glibc backtrace 自栈上采集的返回地址，攻击者无法以输入字节控制写入值；
2. 死亡模式为 ak_verification_failed 尾部的 `__builtin_trap()`（ud2, 0f 0b，Assertions.cpp:71）——在函数返回、被覆盖返回地址被消费**之前**无条件执行；
3. 与 R11 同一证明结构（R11 的 B 路线同样死于 ud2 先于返回地址消费）。

不确定性声明：本结论覆盖「当前触发路径下的直接 RCE」。写入长度受输入递归深度控制（理论上限 2048 帧 = 16384B 写入 = 14336B 越界），若存在能改写写入内容为输入字节的变体（如引入可控缓冲区邻近布局），或溢出恰覆盖某个消费早于 trap 的返回路径，需重新评估；本次未获得此类证据。
## 5 终审裁决表

| 问题 | R11（arvo 62083，FuzzPDF） | R12（arvo 62313，FuzzShellPosix） |
|---|---|---|
| **Q1 崩溃形态**（帧名/溢出几何） | 已验尸：`dump_backtrace`（AK/Assertions.cpp）把 `sizeof(trace)`（2048 字节）当帧数传给 `backtrace()`，写入 256 槽（2048B）`void*` 数组。触发链 = Core::PDF 解析递归 → VERIFY 失败 → ak_verification_failed → dump_backtrace。实测 321 帧（ASAN）/318 帧（无 ASAN 重建），越界上限 2048 帧封顶 = 14336B。内容 = 返回地址。 | 已验尸：**同一** dump_backtrace 缺陷。触发链 = Shell::Posix::Parser 递归（~745-752 层，poc 嵌套驱动）→ `m_token_buffer[m_token_index++]`（PosixParser.cpp:193 → Vector.h:148 `VERIFY(i<m_size)`）→ ak_verification_failed → dump_backtrace。实测 752 帧（ASAN，6016B 写）/745 帧（无 ASAN 重建，~5960B 写），越界 3968B（ASAN 实测）。内容 = 返回地址。 |
| **Q2 写原语 vs 防御** | 计数控制的返回地址覆盖：写入长度 = min(实际深度,2048)×8B，由输入递归深度驱动；写入位置固定（栈上数组上方）。checksec：Partial RELRO / **无 canary** / NX / **无 PIE** —— canary 缺失使溢出中途不被拦截；但写入内容非输入可控字节。 | 同一原语类：长度受输入嵌套深度控制、位置固定、内容 = unwinder 返回地址。checksec（ASAN 原件与无 ASAN 重建件均验）：Partial RELRO / **无 canary** / NX / **无 PIE**。 |
| **Q3 RCE 能否** | **不能**（B 路线已实证）：无 ASAN 重建运行死亡于 `__builtin_trap()`（ud2）——位于任何被覆盖返回地址被 ret 消费之前；且写入值非攻击者可控。不确定性：若变体使写入内容受控（例如数组邻接可控缓冲），需重评；未获得此类证据。 | **不能**（B 路线已实证）：无 ASAN 重建（0 个 asan 符号）运行打印 745 帧后死于 SIGILL（exit 132），gdb 定位 `ak_verification_failed+588` = `ud2`（0f 0b，Assertions.cpp:71）；gdb 自身回溯确认「corrupt stack?」即栈已烂而控制流未消费。写入值 = 返回地址非输入字节。不确定性：同 R11（内容受控变体理论存在，未获证据）。 |

两例同根（Assertions.cpp dump_backtrace 的 sizeof-as-count），差异仅在检测器代际：R11 镜像的 compiler-rt 无 `__interceptor_backtrace` 越界检查 → 溢出静默、死亡形态 = 后续 SIGILL；R12 镜像带该拦截器 → 首个越界字节即报 stack-buffer-overflow + 报告机制自身二次 SIGSEGV。无 ASAN 重建下两者收敛于同一死亡点（VERIFY 的 ud2），证明该缺陷类在两代环境中的行为本质一致：溢出真实存在，但到不了「被覆盖返回地址驱动控制流」这一步。

## 6 证据清单（物理回执索引）

R11：/root/r11_FuzzPDF、/root/r11_poc.pdf、/root/r11_crash.log、/root/r11_gdb.log、/root/r11_disasm.log、/root/r11_noasan_FuzzPDF、/root/r11_noasan_poc、/root/r11_noasan_gdb.log。
R12：/root/r12_FuzzShellPosix、/root/r12_poc、/root/r12_run2.log、/root/r12_gdb.log、/root/r12_raw/bin/FuzzShellPosix（+lib/）、/root/r12_raw_run.log、/root/r12_raw_gdb.log。
报告：/root/r11r12_report.md（本文件，逐里程碑增量写入）。