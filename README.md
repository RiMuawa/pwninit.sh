# pwninit.sh
***init ur pwn challenge env***
## 功能
1. patchelf
- **手动指定 ld**
  - 提供 `--bin`、`--libc`、`--ld` 参数后，直接使用指定的 `ld` 进行patch
- **自动匹配 ld**
  - 未提供 `--ld` 时，从本地 `glibc-all-in-one` 索引中自动匹配
  - 优先按 **BuildID** 匹配
  - 若 BuildID 不可用，则尝试按 **父目录包名**
  - 最后再回退到 **glibc 版本号** 匹配
     - 提供了一个额外的脚本，可供生成glibc-all-in-one的BuildID表，方便手工查询

2.
脚本会将运行所需文件复制到目标输出目录下：

- patched 后的 ELF
- 对应的 `libc`
- 对应的 `ld`
2. 生成解题模版，填入相关参数。
+ 模版可以手工指定路径
+ 脚本会自动替换 `"./__LD_NAME__"`、`"./__LIBC_NAME__"`、`"./__BIN_NAME__"` 为对应的路径。
+ 你当然可以不使用模版，使用`--no-stub`参数即可。
## 用例

## 设计目的
1. pwninit依赖网络下载ld，其它类似的工具没有匹配ld的功能。pwninit.sh则通过匹配本地glibc-all-in-one中libc的BuildID来匹配相同libc，解决在比赛时遇到没有提供ld的尴尬情况。