# SSL / acme.sh

保留自 `liwmj/deploy`，并在融合时补充了 `--nginx-container` 参数。

## install-acme.sh

功能：

- 安装 acme.sh
- 使用阿里云或腾讯云 DNS API 完成 DNS-01
- 为每个域名签发 ECC 证书
- 部署到 `/etc/letsencrypt/live/<domain>/`
- 配置 acme.sh cron 自动续期
- 可选：续期后 reload 指定 Docker Nginx 容器

示例：

```bash
sudo ./install-acme.sh \
  --email admin@example.com \
  --dns aliyun \
  --ali-key "$ALI_KEY" \
  --ali-secret "$ALI_SECRET" \
  --domain example.com \
  --domain api.example.com \
  --nginx-container my-nginx
```

腾讯云：

```bash
sudo ./install-acme.sh \
  --email admin@example.com \
  --dns tencent \
  --tencent-secret-id "$TENCENT_SECRET_ID" \
  --tencent-secret-key "$TENCENT_SECRET_KEY" \
  --domain example.com
```

不传 `--nginx-container` 时，脚本只部署证书，不执行 reload。

## uninstall-acme.sh

```bash
sudo ./uninstall-acme.sh
```

仅删除 acme.sh 主程序、cron 与 `/root/.acme.sh`，保留 `/etc/letsencrypt` 下已部署证书。

## 安全说明

不要把 AccessKey / SecretKey 明文写进脚本或提交到仓库。推荐使用环境变量传参。
