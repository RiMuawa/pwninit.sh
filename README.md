# pwninit.sh
***init ur pwn challenge env***
## 功能
1. 使用patchelf一键替换libc
+ 在提供elf、libc、ld时直接进行替换
+ 在不提供ld时，查询glibc-all-in-one
  + 提供了一个额外的脚本，可供生成glibc-all-in-one的sha表，方便手工查询
2. 生成解题模版，填入相关参数。