# 元件定位器（Component Finder）

一块 ESP32-S3 + 132 颗 LED（查理复用） + iPhone/iPad App + 网页后台。

- **手机/网页搜索元件 → 对应格子的灯亮起**
- 盒子贴二维码，扫一下就知道该放回哪个格子
- 元件数据存在设备里，手机和网页共用同一份，永远一致

## 目录结构

```
component-finder/
├─ firmware/           ESP32-S3 固件（PlatformIO）
│  ├─ include/config.h     Wi-Fi、静态 IP、引脚
│  ├─ src/main.cpp         HTTP 接口 + 灯控制
│  ├─ src/charlieplex.*    查理复用驱动（12 脚 → 132 灯）
│  ├─ src/store.*          元件数据库（LittleFS JSON）
│  └─ data/index.html      网页后台
├─ ios/                SwiftUI App（iPhone + iPad）
├─ tools/              二维码打印脚本
└─ .github/workflows/  云端构建未签名 ipa
```

## 硬件

| 物料 | 数量 | 说明 |
|---|---|---|
| ESP32-S3 开发板 | 1 | USB 供电即可 |
| 直插 LED（红/黄优先） | ≤ 132 | 绿蓝白在 3.3V 下偏暗 |
| 1kΩ 电阻 | 与 LED 同数 | 每颗必串 |
| 杜邦线 | 若干 | — |

12 根 GPIO（`4-15`）按 `n×(n-1)` 规则接，可驱动 132 颗灯，接线见 README 末尾。

## 烧录固件

1. 装 [PlatformIO](https://platformio.org/)（VS Code 插件即可）
2. 打开 `firmware/` 目录
3. 插上 S3，点 `Upload`（烧程序）
4. 再点 `Upload Filesystem Image`（烧网页后台到 LittleFS）

上电后串口会打印拿到的 IP，默认写死 `192.168.1.100`。

## 编译 App（Windows 用户）

1. 把整个仓库推到你的 GitHub 私有仓库
2. 进 Actions，等 `build-ipa` 跑完，下载 `unsigned-ipa` 产物
3. 用 **Sideloadly** 或 **AltStore** 配自己的 Apple ID 自签安装

免费证书限制：7 天重签一次，最多同时 3 个自签 App。

## 接口一览

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/state` | 设备状态（IP、RSSI、运行时长、灯位总数） |
| GET | `/api/parts?q=` | 元件列表，`q` 为空返回全部 |
| POST | `/api/parts` | 新增/更新，body 为元件对象（带 `id` 则更新） |
| POST | `/api/parts/delete` | 删除，body `{"id":"..."}` |
| POST | `/api/light` | 亮灯，body `{"slot":12,"ms":10000}` |
| POST | `/api/light/off` | 全部熄灭 |
| GET | `/api/export` | 导出全部元件 JSON |
| POST | `/api/import` | 导入，body 为元件数组（覆盖） |
| GET | `/` | 网页后台 |

## 二维码规则

盒子上贴的二维码内容就是**格子编号**，例如 `12`，也兼容 `CF:12`。

打印脚本：

```bash
pip install qrcode pillow
python tools/make_qr_sheet.py --count 132 --out qr_sheet.pdf
```

## 接线（查理复用）

```text
12 根 GPIO：4 5 6 7 8 9 10 11 12 13 14 15

编号规则（从 0 开始）：
  id = a*(11) + (b>a ? b-1 : b)     a 为阳极引脚序号，b 为阴极引脚序号

第 0 号灯：阳极 GPIO4  ──[1kΩ]──▶|── 阴极 GPIO5
第 1 号灯：阳极 GPIO4  ──[1kΩ]──▶|── 阴极 GPIO6
...
第 11 号灯：阳极 GPIO4 ──[1kΩ]──▶|── 阴极 GPIO15
第 12 号灯：阳极 GPIO5 ──[1kΩ]──▶|── 阴极 GPIO4
```

引脚序号 = 在 `LED_PINS[]` 数组里的下标，不是 GPIO 号本身。

## 注意

- LED 极性别接反：长脚（正极）朝阳极那侧
- 每颗必须串 1kΩ，否则会反向灌电流，芯片会发烫
- 天线端远离金属柜体，至少留 10mm 净空
