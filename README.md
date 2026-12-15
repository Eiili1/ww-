# W控车（极狐 iOS 控车，第一版）

基于 Yard 旧代码修复：补阿里云滑块、校准控车指令编码、砍 /vctrl 与 hbt 探测通道、
补 tspToken 续期、token 存 Keychain、车况补全、加 WidgetKit 小组件。

## 打包（GitHub 云端 macOS）
1. 把本目录推到 GitHub 仓库（建议新建私有仓库，不要用旧 ww- 的 bundle.zip 方式）。
2. Actions 里手动运行 `build-ipa`（或 push 到 main 自动触发）。
3. 下载 artifact `WCar-ipa`，得到 `WCar.ipa`（ad-hoc 签名）。
4. 用 AltStore / SideStore 以免费 Apple ID 侧载到 iPhone（7 天重签）；
   或把正式签名证书放 GitHub Secrets 后改 build.sh 走正式签名。
   **不要把 .p12 证书和密码提交进仓库**（旧仓库里有，建议吊销重签）。

## 实测顺序
1. 登录：填手机号 → 过滑块 → 收第一条短信 → 登录（自动取 VIN）。
2. 车况授权：发第二条短信 → 填码完成授权 → 自动刷新车况。
3. 核对车况：电量/续航/里程/门锁与官方 App 对比；界面底部有原始状态码。
4. 控车：先在车旁试寻车，再锁车/解锁、空调、车窗；每步回执 CR 显示在状态栏。
5. 小组件：长按桌面添加「W控车」；数据在 App 刷新车况后更新。
   免费签名可能剥离 App Group，小组件可能读不到数据，App 本体不受影响。

## 已知不确定项（需真机验证）
- 滑块票据字段形态按安卓版首选组合（captchaVerifyParam + captchaId + 四字段平铺），
  服务端若拒绝，错误原文会显示在界面上。
- 控车编码已核对安卓版 smali：空调 CMD=2、锁车 CMD=4、寻车 CMD=5、车窗 CMD=6；
  服务端对 iOS 侧请求是否一视同仁需实车验证。
- 胎压/车外温度字段名未完全确认，找到才显示，否则为 --。
- 本地无 Xcode，未编译验证；首次云端打包若报错，把 Actions 日志发回修复。
