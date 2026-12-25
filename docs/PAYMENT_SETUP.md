# DentStudy 支付宝网站支付与会员购买

## 当前购买权限与暂停方式

普通登录用户可通过支付宝全额购买 VIP。服务端在 `/etc/systemd/system/dentstudy.service.d/90-alipay-self-service.conf` 中单独配置两个开关，未设置时均默认关闭。

```ini
[Service]
Environment="DENTSTUDY_MEMBERSHIP_PURCHASES_OPEN=true"
Environment="DENTSTUDY_ALIPAY_SELF_SERVICE=true"
```

| 操作 | 设置及影响 |
| --- | --- |
| 开放普通用户购买 | 两项均为 `true`，同时要求 `DENTSTUDY_ALIPAY_LIVE=true` 且商户配置完整。已是终身会员的账号不能重复购买。 |
| 仅暂停普通用户购买 | 将 `DENTSTUDY_ALIPAY_SELF_SERVICE` 设为 `false`。普通用户的支付宝报价、建单与续付接口返回 `401`，绑定作者仍可在购买总开关开启时使用。 |
| 暂停所有会员付费下单 | 将 `DENTSTUDY_MEMBERSHIP_PURCHASES_OPEN` 设为 `false`，作者也无法建单或续付。单独的石头兑换开关不随之改变。 |

调整上述文件后，依次执行 `sudo systemctl daemon-reload` 和 `sudo systemctl restart dentstudy`，用普通账号检查 `GET /api/v1/stones` 的 `cashPaymentOpen`。不要在商户环境文件中重复定义这两项。

**已有订单**在暂停后仍允许本人查单、申请关闭未付款订单。已发出的收银台链接可能仍可付款。停售时保留 `DENTSTUDY_ALIPAY_LIVE=true`、商户配置和回调路由，确保延迟到账仍可验签入账。状态未核实前不要手工改订单或返还抵扣。

新发出的电脑和手机收银台使用同一个固定截止时间 `time_expire`，按订单创建时间加 30 分钟计算，重签不延长。用户只查看订单时，支付宝返回 `ACQ.TRADE_NOT_EXIST` 会保留待付状态。仅在用户明确关闭本人订单时，服务端等待支付期限加 1 分钟缓冲结束，并经两次已验签查询均确认查无交易，才关闭本站未付款记录。窗口内返回 `reason=cashier_window` 和剩余秒数。旧版链接曾使用相对过期时间，核对历史异常单时还应确认近期有无重新签发。

**作者权限**仍要求绑定邮箱和用户 ID 同时匹配。混合抵扣、支付预览、专用套餐接口 `/api/v1/vip/plans`、退款和微信支付操作仍仅限绑定作者。微信真实支付保持关闭。

### 历史记录（2026-10-20）

当时仅允许作者测试，商户签约、应用绑定和只读验签查单已核对。当时的权限和绑定进度仅反映旧版本。只读查单无法证明真实扣款、回调或退款已验收。

## 先分清网络、白名单和密钥

- **后端/API**：后端是服务器上的 Python 程序。API 是网页向它请求数据的约定；“路由”是一个 API 地址，例如 `/api/v1/payments/alipay/notify`。
- **公网出口 IP**指本台 ECS 主动连接支付宝、微信等外部服务时，对方看到的来源 IP。它不是访问者的 IP，也不是域名。
- **服务器 IP 白名单**：支付宝用它限制“哪台服务器可以调用支付宝接口”。在开放平台核对规则是否包含服务器实际公网出口 IP。不要填写 `127.0.0.1`、浏览器所在 IP 或域名。若以后迁移机器、NAT 或云平台，出口 IP 可能变化，必须重新核对。
- **异步通知/回调（`notify_url`）**：付款后，支付平台从互联网向 DentStudy 发一个已签名的 HTTPS POST 请求。它与白名单方向相反：白名单管“本站出去”，回调管“支付平台进来”。
- **端口与 Nginx**：外网只需要访问 HTTPS `443`（HTTP `80` 只负责跳转/验证）；Nginx 再把 `/api/` 转给只监听本机的 `127.0.0.1:8787`。不要把 `8787` 开到公网或填写到支付平台。

## 上线前必须完成的业务决定

1. 公开并审核会员权益、有效期、自动续费情况（本项目不实现自动续费）、退款/争议处理时限、客服方式、用户协议和隐私说明。页面不再能声称“免费项目”或“无商业用途”。
2. 新用户注册后有 7 天 VIP 体验。月卡首月 ¥9.90，之后每次手动续费 ¥15.90。季卡 3 个月 ¥35.90，半年卡 6 个月 ¥59.90，年卡 12 个月 ¥89.90，终身 VIP ¥239.00。各套餐均不自动续费。年卡月均金额仅作比较，按年一次支付。
   首月优惠按账号限一次，历史月卡支付、退款和全额积分兑换均计入，体验期不消耗优惠。新价格仅适用于新订单。有效待付单续付、已付订单到账及退款均使用订单创建时记录的套餐和金额。后台按抵扣前总价校验首月优惠，旧版 ¥1 首月仍计入。
3. 应用目前已显示“已上线”，无需再等待这一步审核。服务器出口 IP、白名单、密钥和只读查单均已核对；支付宝已在负责人明确授权后开启。首次收款后仍必须核对回调、查单/对账和退款流程。

## 服务器机密配置

只在生产服务器创建 `/etc/dentstudy/dentstudy-payments.env`，由 root 读取。私钥和支付宝公钥使用单独 PEM 文件，并限制为 root 可读；不要将其放入 Git、Flutter 构建产物、浏览器、本地题库或聊天记录。下面的文件名只是推荐的安全命名；填写前必须确认它们对应的实际 root-only 文件，不能因为服务器上“有一个 PEM”就猜测用途。

| 名称 | 来自哪里 | 在本项目中的角色 |
| --- | --- | --- |
| **应用私钥** | 商户/开发者生成并保管 | `DENTSTUDY_ALIPAY_PRIVATE_KEY_PATH`；服务器用它对发往支付宝的请求签名。绝不上传或发送。 |
| **应用公钥** | 由应用私钥导出并上传到支付宝开放平台 | 供支付宝验证本站请求；**不要**填入 `DENTSTUDY_ALIPAY_PUBLIC_KEY_PATH`。 |
| **支付宝公钥** | 从支付宝开放平台下载 | `DENTSTUDY_ALIPAY_PUBLIC_KEY_PATH`；服务器用它验证支付宝异步通知的签名。 |

```ini
# DentStudy 网页应用的公开应用 ID（不是密钥）
DENTSTUDY_ALIPAY_APP_ID=你的应用ID
# 支付宝商家/收款方 user_id，用于严格校验异步通知的 seller_id
DENTSTUDY_ALIPAY_SELLER_ID=你的支付宝user_id

# 以下两项用于识别支付作者。缺少任一项会关闭作者权限，不影响普通用户自助购买。
DENTSTUDY_PAYMENT_AUTHOR_EMAIL=已绑定作者邮箱
DENTSTUDY_PAYMENT_AUTHOR_USER_ID=注册后由服务器管理员写入的users.id

# 仅 root 可读的 PEM 文件；第二个必须是“支付宝公钥”，不是“应用公钥”。
DENTSTUDY_ALIPAY_PRIVATE_KEY_PATH=/etc/dentstudy/alipay-app-private-key.pem
DENTSTUDY_ALIPAY_PUBLIC_KEY_PATH=/etc/dentstudy/alipay-platform-public-key.pem

# 必须与生产 HTTPS 域名一致；不要填开放平台的“应用网关”字段。
# 每笔 alipay.trade.page.pay 请求会单独传入 notify_url。
DENTSTUDY_ALIPAY_NOTIFY_URL=https://dentstudy.uno/api/v1/payments/alipay/notify
DENTSTUDY_ALIPAY_RETURN_URL=https://dentstudy.uno/payment-complete

# 价格与期限由代码中的服务端套餐表核定；无需设置单独金额或期限环境变量。

# 线上默认网关；沙箱验证时才临时替换为支付宝沙箱网关。
DENTSTUDY_ALIPAY_GATEWAY=https://openapi.alipay.com/gateway.do

# 支付宝真实收款独立开关：当前已由负责人明确授权开启。
DENTSTUDY_ALIPAY_LIVE=true
# 微信支付采用独立开关；未完成微信联调前保持 false。
DENTSTUDY_WECHAT_PAY_LIVE=false
# 旧版共享开关：仅供旧环境诊断，不能开启任一渠道；保持 false。
# 只有上面两个独立开关才分别控制支付宝和微信，互不继承。
DENTSTUDY_PAYMENTS_LIVE=false
```

示例权限：`install -m 600 -o root -g root /dev/null /etc/dentstudy/dentstudy-payments.env`；应用私钥必须为 `600 root:root`，支付宝平台公钥应由 root 管理（可为 `644 root:root`，它不是秘密）。仅由有服务器权限的人在服务器上填写这些值；不要把私钥、APIv3 密钥或完整环境文件粘贴给聊天助手。本项目借助服务器已安装的 `openssl` 进行 RSA2 签名和验签，部署前须验证 `openssl version` 可运行。

## 服务端流程与接口

| 路径 | 用途 | 安全要点 |
| --- | --- | --- |
| `GET /api/v1/stones` | 登录后查询套餐及本人待支付订单 | `cashPaymentOpen` 表示可用全额支付，`mixedPaymentOpen` 仅可能对作者开启 |
| `GET /api/v1/payments/alipay/offer` | 自助开放时登录可查报价，关闭时仅作者可查 | 购买总开关关闭或渠道不可用时返回 `available=false` |
| `POST /api/v1/payments/alipay/checkout` | 获取电脑或手机网站支付地址 | 普通账号须提交整数分 `expectedPriceFen`，`stoneCount` 仅限 0。服务端核价，传入 `resumeOrderId` 时只恢复本人指定的待付单，原单已关闭则拒绝新建 |
| `POST /api/v1/payments/alipay/notify` | 接收支付宝表单回调 | 校验 RSA2 签名、`app_id`、`seller_id`、金额、订单归属和交易号；只在 `TRADE_SUCCESS`/`TRADE_FINISHED` 时原子授予会员 |
| `GET /api/v1/payments/alipay/orders/{id}` | 支付返回页确认订单状态 | 仅订单本人可读取；已部署的后端会在支付宝渠道已开启且订单待支付时签名调用 `alipay.trade.query`，作为漏回调恢复路径 |
| `POST /api/v1/payments/alipay/close` | 关闭本人未付款订单 | 先验签查单。待付款交易向支付宝关单，关单响应不确定时重新查单。已付、已关或已退款直接返回当前状态。 |
| `POST /api/v1/payments/alipay/refund` | 退款 | 仅作者账号；仅允许安全回退当前最新会员期限的全额退款，其他订单需人工核对 |

浏览器回跳只展示服务端查询到的订单状态，**不会**因为 URL 参数、本地存储或前端按钮自行开通 VIP。支付宝异步通知是正常的自动授予路径；已部署的服务端签名查单仅用于恢复延迟或漏送的通知。两条路径都会在服务端核对订单号、交易号和金额；相同交易按支付宝交易号幂等处理。

签名查单由订单请求触发。另需定期对账，核对漏送通知和未完成订单。

## 微信支付（网页扫码 Native）

微信 Native 的后端草稿路由已部署，**不等于微信支付已开通或可收款**。生产真实扣款默认关闭。后端可创建 Native 支付订单并返回 `code_url`，但还需要前端接入二维码展示和支付状态轮询后才能供用户扫码。微信回调必须先用微信支付平台公钥验签，再用 APIv3 密钥解密，并严格核对 AppID、商户号、订单号、金额、币种和支付状态后才写入会员。订单页查状态时，后端也会向微信查单，以补偿延迟/漏送的通知。关闭订单会请求微信关单接口。

微信支付配置使用独立开关，不会因为开启微信而顺带启用支付宝。不要设置共享的 `DENTSTUDY_PAYMENTS_LIVE=true`；它仅供旧环境诊断，不能作为开关。只在微信商户资料、前端二维码页面、回调、退款流程和测试全部验收后，单独开启 `DENTSTUDY_WECHAT_PAY_LIVE=true`。支付宝自助购买条件见本文开头。

微信商户后台需要准备这些值/文件：

| 配置 | 在哪找 / 是什么 | 例子或安全要求 |
| --- | --- | --- |
| `DENTSTUDY_WECHAT_PAY_MCH_ID` | 微信支付商户号 | 数字 ID；不是个人微信号 |
| `DENTSTUDY_WECHAT_PAY_APP_ID` | 与网页支付产品绑定的 AppID | `wx...`；必须已在商户平台关联 |
| `DENTSTUDY_WECHAT_PAY_CERT_SERIAL` | 商户 API 证书序列号 | 证书管理页中的十六进制序列号 |
| `DENTSTUDY_WECHAT_PAY_PRIVATE_KEY_PATH` | 商户 API 证书工具生成的商户私钥 PEM | root-only 文件，绝不发给前端/微信客服/聊天 |
| `DENTSTUDY_WECHAT_PAY_PUBLIC_KEY_ID` | 微信支付平台公钥 ID | `PUB_KEY_ID_...`；与平台公钥文件配套 |
| `DENTSTUDY_WECHAT_PAY_PUBLIC_KEY_PATH` | 下载的微信支付平台公钥 PEM | 用于校验微信响应和支付通知 |
| `DENTSTUDY_WECHAT_PAY_API_V3_KEY` | 商户平台 API 安全页设置的 APIv3 密钥 | 32 个 UTF-8 字节；用于解密通知，不是证书私钥 |
| `DENTSTUDY_WECHAT_PAY_NOTIFY_URL` | 支付成功通知地址 | `https://dentstudy.uno/api/v1/payments/wechat/notify` |
| `DENTSTUDY_WECHAT_PAY_LIVE` | 微信独立扣款总开关 | 全部验收前为 `false` |

密钥、证书文件只能经 SSH 在服务器 root shell 中配置；本项目不会要求你把内容贴到聊天或发到浏览器。服务器还需安装 [backend/requirements.txt](../backend/requirements.txt) 中固定版本的 `cryptography`，仅用于 AES-GCM 解密。商户证书与 APIv3 密钥如何获取/用途请看[微信支付开发必要参数说明](https://pay.wechatpay.cn/doc/v3/merchant/4013070756)，不要把“API 密钥”误当成“商户私钥”。

| 路径 | 用途 | 安全边界 |
| --- | --- | --- |
| `GET /api/v1/payments/wechat/offer` | 绑定作者查询是否可售 | 密钥缺失/功能关闭时 `available=false` |
| `POST /api/v1/payments/wechat/checkout` | 按 `planId` 创建所选套餐订单并取二维码链接 | 仅绑定作者，金额、套餐、期限由服务端核定 |
| `GET /api/v1/payments/wechat/orders/{id}` | 查询本人订单 | 仅绑定作者，服务端查微信状态并处理漏掉的成功回调 |
| `POST /api/v1/payments/wechat/close` | 关闭本人未付款订单 | 仅绑定作者，已支付订单不能关闭 |
| `POST /api/v1/payments/wechat/notify` | 微信异步通知 | 无需用户登录；平台公钥验签 + APIv3 解密才接纳 |

当前微信退款接口/退款通知对账尚未实现，因此，**尽管扫码下单、支付通知和关单路由可以部署，真实微信收款仍须保持关闭**。上线之前要补齐与验收全额退款、退款回调、会员回退策略和人工对账；也要把 `code_url` 做成用户真正能扫码的网页 UI。实现的是 HTTPS API 路径，外界不需要另开防火墙端口；Nginx 仍把 `/api/` 转发到本机 127.0.0.1:8787。

生产 Python 服务用隔离环境 `/opt/dentstudy-venv` 运行；新增 Python 库时需更新依赖文件并在这个环境安装，再重启服务。微信回调/下单路由虽然已经随此版 API 上线，但没有商户配置时 offer 返回不可购买，匿名探测返回登录错误，真实付款按钮不会被打开。

## 运行核对清单

1. 确认支付宝渠道、会员购买和自助购买开关符合预期，微信和旧的 `DENTSTUDY_PAYMENTS_LIVE` 均保持 `false`。
2. 确认应用已上线，电脑及手机网站支付产品可用，签名方式为 RSA2，白名单包含当前服务器公网出口 IP。
3. 分别检查访客、普通账号和支付作者权限。普通账号可按开关购买，但无法查询或关闭其他人的订单。
4. **核对密钥角色而不泄露内容**：由服务器管理员确认应用私钥、应用公钥、支付宝公钥各自来源正确；当前应用私钥与应用公钥已验证为同一对，官方“支付宝公钥”已保存为平台公钥文件。不要覆盖现有私钥。确认私钥与环境文件为 `root:root`、`600`。
5. **核对路由和网络**：检查 `https://dentstudy.uno/api/health` 返回正常；确认回调 URL 是 `https://dentstudy.uno/api/v1/payments/alipay/notify`，Nginx 把 `/api/` 转发到本机 `127.0.0.1:8787`，且公网没有暴露 `8787`。
6. **验收已部署的恢复能力**：在隔离环境中验证待支付订单的 `alipay.trade.query` 恢复路径；制定/演练周期性或人工对账补单流程；验证错误金额、错误 `seller_id`、错误签名、未知订单均返回 `failure` 且不授予会员；验证未付款关单和一笔最新订单的全额退款不会误缩短后续会员期。
7. **沙箱或受控测试**：使用与生产隔离的沙箱应用、密钥和网关，验证“建单 → 收银台 → 已签名通知 → 订单 `paid` → 会员到期时间写入 → 重放同一通知不重复延长”。不要把沙箱与生产密钥混用。
8. 如需真实交易验收，先取得测试付款人的授权。完成受控交易后，在支付宝侧与本地订单、会员有效期之间对账，并保留验收记录。

若出现 404，先区分本站 API 路由与支付宝上游响应。前者检查已部署版本及反向代理，后者核对网关、接口权限和支付宝返回的 `sub_code`。
