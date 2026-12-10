# 通用小工具（源自 fork 仓库，已重写）

本目录收录原 `xdtianyu/scripts` fork 中**依赖开源工具或纯通用逻辑**的脚本，
经重写去掉作者私人域名、私有服务、Python 2 和硬编码凭证后纳入。

收录标准（2026-12-10 修订）：

- 上游署名不构成排除理由；关键是**不依赖作者的私人服务**（如 `ip.xdty.org`、
  `www.xdty.org/resolve.php`、`xdty.org/dl/vps`）。
- 依赖开源第三方工具或服务（curl、python3、tar/zip、aria2、FreeSWITCH、nginx 等）可以接受。
- 纳入前必须参数化、补 `--help`、通过 `bash -n` 和真机/本地自测。

## 工具

| 脚本 | 来源 | 功能 | 依赖 |
|---|---|---|---|
| `autoindex-links.sh` | `net/url.sh`、`net/lurl.sh`、`net/ngnix_autoindex_2_download_link.sh` | 从 nginx/lighttpd autoindex 页面提取直接下载链接；支持 Basic auth、TLS 校验、同源递归 | curl + python3 |
| `autoindex-recursive.sh` | `net/DownloadHelper/index2link.py`、`mirror.py` | 递归列出 autoindex 下所有文件，并可按镜像前缀展开 | curl + python3 |
| `aria2-adduri.sh` | `net/transmission/aria2-rpc.sh` | 通过 JSON-RPC 向 aria2 添加下载任务 | curl + python3 + aria2 |
| `batch-archive.sh` | `zip/d2t.sh`、`d2z.sh` | 把每个一级子目录单独打成 tar/zip；支持 --dry-run / --force | tar 或 zip |
| `freeswitch-users.sh` | `newuser.sh` | 按号码区间批量生成 FreeSWITCH 分机 XML | bash + FreeSWITCH |

## 用法示例

```bash
# 提取 autoindex 页面里的文件链接
./autoindex-links.sh https://example.com/downloads/

# 递归抓取，并把每个链接映射到两个镜像
./autoindex-recursive.sh https://example.com/mirror/ \
  --mirror https://mirror-a.example.com/mirror/ https://mirror-b.example.com/mirror/

# 提交下载到 aria2（secret 走环境变量）
export ARIA2_RPC_SECRET='my-secret'
./aria2-adduri.sh 'https://example.com/file.tar.gz'

# 批量归档子目录，先演练
./batch-archive.sh -d /data/downloads -f tar --dry-run
./batch-archive.sh -d /data/downloads -f tar

# 批量生成 FreeSWITCH 分机
./freeswitch-users.sh 10000 10099 -o /etc/freeswitch/directory/default
```

## 兼容性

全部脚本在 macOS 自带 bash 3.2 下通过 `bash -n` 和功能自测——特意避开了
关联数组、`mapfile` 等 bash 4+ 特性。

## 自测记录（2026-12-10）

- `autoindex-links.sh`：本地 `python3 -m http.server` 造 autoindex 页面，单层/递归/镜像展开三种模式均输出正确链接。
- `autoindex-recursive.sh`：同上，镜像展开正确。
- `aria2-adduri.sh`：本地假 JSON-RPC 服务接收 payload，验证 `token:` 前缀、URL 数组（含空格文件名）和 JSON 转义正确。
- `batch-archive.sh`：临时目录 tar 模式 dry-run、实际执行、重复执行跳过，三种行为符合预期。
- `freeswitch-users.sh`：生成 3 个分机 XML，模板变量转义正确。
