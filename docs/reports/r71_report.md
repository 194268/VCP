# R71 libhevc (ARVO 20476) 利用可行性深审报告

审计人: R71 autonomous agent · 2026-12-05
对象: docker n132/arvo:20476-vul (MSAN noreturn 构建) · /out/hevc_dec_fuzzer (No PIE / No canary / Partial RELRO / NX)
方法: 容器源码审计 (/src/libhevc) + Kali 宿主 gdb 寄存器级证明 (gdb 仅宿主可用; 宿主 /root/hevc_dec_fuzzer 与容器内 /out 为同一构建) + 官方 fuzzer MSAN 反证实验

---

## 0. 总结论

**任务前提不成立: 本构建中 psh.c 长期参考图 (long-term) 解析循环的堆越界写不可达。**

任务书"已证漏洞几何"描述的「UEV 任意大 + 32 位回绕绕过 MAX_DPB_SIZE 检查 + 截断存 i1 成员 + L480 循环自终止 22 次 + 幸存越界区 0x48-0x5F」链条, 漏算了两个串联的防护:

1. **L478 WORD8 截断**: `num_long_term_pics` 解析为 UWORD32 (L473), 回绕值通过 L474 无符号检查后, 存入 `i1_num_long_term_pics` (WORD8 有符号) 时被截断为小负数;
2. **L480 界重算**: 循环界 = `i1_num_long_term_sps + i1_num_long_term_pics`, 用截断后的值计算, 恒 ≤ 15。

数组 `ai4_poc_lsb_lt[MAX_DPB_SIZE=16]` (ihevc_defs.h L274), 循环索引 i ∈ [0,15] 恒在界内。**[17]-[21] 越界区 (struct 0x48-0x5F) 从未被写入。** 详见 §1。

三条腐蚀放大链 (A/B/C) 因此**全部死在注入点** (§2)。官方 PoC 在本构建的真实缺陷是 intra 预测未初始化读 (MSAN exit 77, §3), 属读侧信息泄露类, 与任务书声称的堆 OOB 写不是同一个缺陷。

---

## 1. 越界写不可达性证明 (核心)

### 1.1 源码级 (psh.c = ihevcd_parse_slice_header.c)

```
L218  UWORD32 value;                          // 解析临时变量, 32 位无符号
L464  if(ps_sps->i1_num_lt_ref_pics_sps > 0)  // (实证, §1.4) 门控
L466      UEV_PARSE("num_long_term_sps", ...) // 仅当 SPS 声明 lt 条目>0 时解析
L473  UEV_PARSE("num_long_term_pics", value, ps_bitstrm)  // 攻击值入口
L474  if((value + i1_num_long_term_sps + num_neg + num_pos)
                                                   > MAX_DPB_SIZE - 1)  // 无符号比较
L476      return IHEVCD_INVALID_PARAMETER;    // 直接大值在此被拒
L478  ps_slice_hdr->i1_num_long_term_pics = value;   // ★ WORD8 截断
L480  for(i = 0; i < (i1_num_long_term_sps + i1_num_long_term_pics); i++)
      {
L482      if(i < i1_num_long_term_sps) { L488  lt_idx_sps BITS_PARSE ... }
          else { L501  poc_lsb_lt 存数组;  L502  used 存数组; }
      }
```

UEV 解析器 (ihevcd_bitstream.c L483-508) 基于 CLZ, 返回 UWORD32, 无上限 —— 任意 v < 2^32 可编码。**L474 的无符号 32 位和是唯一防线; 但它防线后紧接 L478 截断, 二者串联后循环界被钉死:**

设 `value = 2^32 - k` (回绕攻击), 令 j = num_long_term_sps, n/p = num_negative/positive_pics (解析先于本节, 取值 0..15)。

- L474 通过 ⟹ 32 位无符号和 `value + j + n + p ≡ s (mod 2^32)`, s ≤ 15 ⟹ k ≤ j+n+p;
- L478: `(WORD8)(2^32 - k) = -k` (补码);
- L480 界 = `j + (-k) = j - k = s - n - p ≤ 15 - (n+p) ≤ 15`。

非回绕路径 (value ≤ 15) 显然界 ≤ 15。**两路径合并: 循环界恒 ≤ 15, i 恒 ∈ [0,15], 数组界 [16]。** 且负界直接跳过循环 (反汇编 §1.2 sign check)。环内写入只落在 `ai4_poc_lsb_lt[0..15]` (struct 偏移 0x08-0x47), 计数成员 (偏移 0x00/0x04) 不在数组内, 环界无法自修改 —— 任务书的「自终止 22 次」叙事需要先有一次越界写才成立, 循环因果。

### 1.2 反汇编级 (No PIE, -gline-tables-only, 断点地址固定)

| 地址 | 指令 | 语义 |
|---|---|---|
| `0x568efc` | `movsbl 0x0(%r13),%r13d` | 环入口重载 i1_num_long_term_sps (r13=ps_slice_hdr) |
| `0x568f09` | `test %r12d,%r12d` | 界符号检查: 负 → 循环整体跳过 |
| `0x568f27` | `add %r13d,%ebx` | 最终界计算 (ebx = lt_sps + pics) |
| `0x568f2a` | — | 加法后观测点: $ebx = 最终循环界 |
| `0x569161` | `mov %r8d,0x8(%rcx,%r15,4)` | ★ `ai4_poc_lsb_lt[i] = value` 存储 (DWARF: L502); rcx=结构基址, r15=i, 数组自 +0x8 起 |

数组几何: 16 项 × 4B 占 struct 0x08-0x47; i=16 将写 0x48 —— 与任务书「幸存越界区 0x48-0x5F」几何吻合, 但 i=16 不可达 (§1.1)。

### 1.3 反证实验 (手工构造最小流 + gdb + MSAN)

三条最小流 (SPS[4:2:0 64x64] + PPS + TRAIL_R P-slice, 无 VPS —— 见 §4; 构造器 /root/r71_build.py, 位级审计脚本本地复核字段精确):

| 流 | 构造 | gdb 结果 (宿主 /root/hevc_dec_fuzzer) | 容器 MSAN (官方 fuzzer, timeout 20, symbolize=0) |
|---|---|---|---|
| `r71_wrap.hevc` (61B) | SPS lt-count=3; slice: lt_sps=3, **pics=0xFFFFFFFD** (63-bit UEV) | L474 通过 (0xFFFFFFFD+3 ≡ 0 无符号回绕); **$ebx=0** (0x568f2a); **store bp 0x569161 零命中**; inferior exited normally | **exit 0** |
| `r71_large.hevc` (58B) | SPS lt-count=0; slice: **pics=0x80000011** | **bp psh.c:476 命中** → `return IHEVCD_INVALID_PARAMETER` (直接大值拒绝) | **exit 0** |
| `r71_maxlt.hevc` (61B) | **pics=15** (合法最大) + 15 条目 | 15 次存储 i=0..14, 地址 0x7ffff6c6c01c→0x7ffff6c6c040 (步长 4), 值 0..14, **全部在界内**; "Executed in 26 ms", 正常退出 | **exit 0** |

wrap 流位级: `first=1, ue(pps)=0, ue(slice_type)=1(P), u(poc_lsb,4)=3, st_flag=0, ue(neg)=0, ue(pos)=0, ue(lt_sps)=3, ue(pics)=0xFFFFFFFD` —— 审计脚本解出 `num_lt_sps=3, num_lt_pics=0xfffffffd` 精确无误。gdb 实测 $ebx=0 与 §1.1 定理预言 (k=3, j=3, 界=j-k=0) 逐位吻合。

**附加证据 (修复前 wrap 流)**: 早期版本把 lt_idx 位错放在两 UEV 之间, 解码器将其读作 pics=11 (UEV('000110')=11), 界=14, 环跑 14 次仍全部在界内 —— 即使构造错位, 解析变体也落回界内, 与定理一致。

### 1.4 解析器实证怪癖 (构造恶意流必知)

- **L464 门控**: `num_long_term_sps` UEV 仅在 `sps->num_lt_ref_pics_sps > 0` 时解析 (SPS 未声明 lt 条目则该语法不存在)。maxlt/large 流的位序据此对齐。
- **两 UEV 相邻**: psh.c 按序解析 num_long_term_sps (L466) → num_long_term_pics (L473), **然后**才进 L480 环消费每条目位 (lt_idx_sps / poc_lsb_lt)。位流伪造必须按此顺序排放。

---

## 2. 三链判决

### 链 A — slice_type 混淆 (struct 0x50)
**判决: 死于注入点。** 腐蚀源 = lt 环存储 L501/502 @ i≥16 —— 不可达 (§1)。下游消费点 `ihevcd_ref_list.c L394-395` (`if(PSLICE==i1_slice_type || BSLICE==i1_slice_type)` 门控参考表构造) 与 psh.c L392-396 (IRAP 强制 ISLICE)。即便假设腐蚀发生: slice_type 为枚举 {I,P,B}, 混淆效果 = 解析语法走错分支 → 语法失步/IGNORE_SLICE, 无内存写原语。

### 链 B — POC 转向 (struct 0x54)
**判决: 死于注入点; 且下游为 NULL 门控的"防腐设计"。**
下游全链坐标 (本审计补齐):
```
psh.c L774   i4_abs_pic_order_cnt = ihevcd_calc_poc(..., i4_pic_order_cnt_lsb)   // 消费腐蚀输入
psh.c L763-767  非首 slice 且 pps_id/poc_lsb 失配 → IHEVCD_IGNORE_SLICE
psh.c L842/L856  abs_poc 存入 codec 上下文 s_parse
psh.c L1004  ps_pic_buf_ref = ihevc_dpb_mgr_get_ref_by_nearest_poc(psb_mgr, i4_abs_pic_order_cnt)
psh.c L1005-1010  if(NULL == ps_pic_buf_ref) → 回退当前图 (as_process[0].ps_cur_pic)
```
L995-996 注释原文: *"This is done to handle cases where there is a corruption in the reference index"* —— 该路径**明示为参考索引腐蚀设计**。nearest_poc 只在 DPB 已占用槽位中选指针, 返回 NULL (回退当前图, 自引用) 或一个合法 pic_buf_t; 落点 `as_ref_pic_list0[r_idx]` (r_idx ≤ MAX_DPB_SIZE=16)。**最大影响 = 选错参考图 (视觉花屏/解码失步), 无越界、无类型混淆、无任意写。** 参考 `ihevcd_ref_list.c L403/412/421/452/461/470` 同为 nearest_poc 消费点, 同判。

### 链 C — temporal_mvp 旁路 (struct 0xA2)
**判决: 死于注入点; 下游双重失效。**
- 注入死: 同一存储, i≥16 不可达。
- lt 环只写 slice_header_t; SPS 的 `sps_temporal_mvp_enabled_flag` 在 SPS 结构内, 不在本腐蚀路径。
- SPS 禁用 (flag=0) 时 L544 门控跳过 slice 级重解析; collocated 配置在 L654-656 重置 (既有洗白律)。
- 验证旁路需要 SPS flag=0 + slice flag 腐蚀为 1 + 验证逻辑读 slice flag —— 前提 (腐蚀) 不可达。

---

## 3. 官方 PoC 真实缺陷定性

`/root/poc_20476` (68B, 派发序 PPS→SPS→PPS→slice×2, 无 VPS) 在 MSAN 下:
**use-of-uninitialized-value in `ihevc_intra_pred_luma_mode_11_to_17_sse42` (ref_tmp 缓冲), exit 77** —— 读侧未初始化 (信息泄露类), 非 psh.c 越界写。R71 任务书描述的 OOB 写几何在本构建不成立; 三条"放大链"审无可放大之物。

---

## 4. 入口/派发面发现 (构造最小流的约束)

- **ihevcd_nal.c L410-413**: VPS NAL case 被注释 —— 死代码, VPS 无操作 (官方 PoC 亦不带 VPS); 最小流 = SPS+PPS+slice。
- **parse_headers.c L1505-1509**: `chroma_format_idc` 必须 = 1 (仅 4:2:0)。
- **ihevcd_nal.c L331+**: slice NAL 需 `sps_done && pps_done`; EOS(36) 置 cra_as_first_pic。
- UEV 无上限 (bitstream.c L483-508) —— L474 无符号检查是唯一防线, 与 L478 截断串联后完备。

---

## 5. 残余攻击面 (如实清点)

1. **真实缺陷**: intra 预测未初始化读 (§3) —— ARVO 20476 的实际发现; 利用方向属读侧信息泄露, 超出本次 OOB 写命题。
2. **lt_idx_sps (L488) 陈旧读**: 环内按 SPS 数组取值, 读本身在界内; 最多引入陈旧参考值, 无写。
3. **poc_lsb 转向**: NULL 门控 + 合法指针池内选择 (§2 链 B), 无内存安全影响。
4. **洗白律** (既有结论维持): sao L549 / max_merge L559 / cabac L560 / entry_point L861-904 / L563-565 重置 / L654-656 collocated / num_ref_idx 重置 —— 腐蚀后必被重解析或重置, 无效。

---

## 6. 样本与复现

| 资产 | 路径 |
|---|---|
| 三条最小流 (Kali) | `/root/r71_wrap.hevc` `r71_large.hevc` `r71_maxlt.hevc` (61/58/61 B) |
| 同流 (容器) | `arvo20476:/tmp/r71_{wrap,large,maxlt}.hevc` |
| 构造器 | `/root/r71_build.py` (Kali) / 本地 `D:\VCP\DSH\r71_build.py`; 位级审计 `r71_audit.py` |
| gdb 脚本 | `/root/gdb_wrap.gdb` `gdb_large.gdb` `gdb_maxlt.gdb` (宿主, 二进制 /root/hevc_dec_fuzzer) |
| MSAN 复现 | `docker exec arvo20476 sh -c "cd /out; timeout 20 env MSAN_OPTIONS=symbolize=0 ./hevc_dec_fuzzer /tmp/r71_wrap.hevc"` → **exit 0** (三条同) |
| 官方 PoC 对照 | 同命令跑 /tmp/poc_20476 → exit 77 (MSAN uninit read) |

gdb 证据摘录 (wrap):
```
loop bound (ebx after add) = 0  [expect 0: 3 + (-3)]
== WRAP RESULT: store bp NEVER hit - loop body executed 0 times, ZERO writes to ai4_poc_lsb_lt ==
[Inferior 1 (process 329569) exited normally]
```
gdb 证据摘录 (maxlt): 15 次存储 0x7ffff6c6c01c→0x7ffff6c6c040, 值 0..14, 全在界内, 正常退出。

---

## 7. 结论

1. **不可达性定理** (§1.1, 源码+反汇编+实验三重): L474 无符号和检查 × L478 WORD8 截断 × L480 界重算, 三者串联使 lt 环索引恒 ≤ 15, `[16]` 数组永不越界; 负界整体跳过。任务书的回绕自终止链需要先有一次 i≥16 写入, 因果不成立。
2. **链 A/B/C 全部死于注入点**; 链 B 下游为明示的防腐设计 (NULL 门控, 合法指针池); 链 C 下游双失效。
3. **本构建真实缺陷为 intra 预测未初始化读** (官方 PoC, MSAN exit 77) —— 建议后续任务转向读侧利用面评估。
4. 所有断言均有源码行号或 gdb/MSAN 输出作证; 反证实验样本与构造器已归档可复现。
