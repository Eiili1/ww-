import SwiftUI
import CoreBluetooth
import UIKit

// MARK: - 蓝牙扫描验证页
// 目的：先验证手机能不能扫到车辆的 BLE 广播、能不能连上并读到
// 服务/特征，为以后蓝牙钥匙（无感解锁/启动）探路。
// 注意：这一页只扫描/连接/读取，不发送任何控制指令，
// 不会解锁车辆，也不能代替官方蓝牙钥匙启动。

struct BLEDevice: Identifiable {
let id: UUID
var name: String
var rssi: Int
var serviceUUIDs: [String]
var manufacturerHex: String
var txPower: Int?
var connectable: Bool
var lastSeen: Date
}

struct BLECharacteristicInfo: Identifiable {
let id: String // serviceUUID + "/" + charUUID
var uuid: String
var properties: String
var readable: Bool
var valueText: String = "（未读）"
}

struct BLEServiceInfo: Identifiable {
let id: String // service UUID
var uuid: String
var characteristics: [BLECharacteristicInfo] = []
}

final class BLEManager: NSObject, ObservableObject,
CBCentralManagerDelegate, CBPeripheralDelegate {
@Published var stateText = "蓝牙初始化中…"
@Published var isScanning = false
@Published var devices: [BLEDevice] = []
@Published var connectedID: UUID?
@Published var connectingID: UUID?
@Published var services: [BLEServiceInfo] = []
@Published var logLines: [String] = []

private var central: CBCentralManager!
private var peripherals: [UUID: CBPeripheral] = [:]
private var connectedPeripheral: CBPeripheral?

override init() {
super.init()
// 进入本页才创建，系统此时弹蓝牙权限（Info.plist 已声明用途）
central = CBCentralManager(delegate: self, queue: .main)
}

private func log(_ text: String) {
let t = DateFormatter()
t.dateFormat = "HH:mm:ss"
logLines.append("\(t.string(from: Date())) \(text)")
if logLines.count > 80 { logLines.removeFirst(logLines.count - 80)}
}

// MARK: 扫描 / 连接

func startScan() {
guard central.state == .poweredOn else {
log("蓝牙未就绪（\(stateText)），无法扫描")
return
}
devices.removeAll()
isScanning = true
// 不限服务 UUID 全扫；允许重复广播以便 RSSI 实时更新
central.scanForPeripherals(
withServices: nil,
options: [CBCentralManagerScanOptionAllowDuplicatesKey: true])
log("开始扫描 BLE 广播…")
}

func stopScan() {
guard isScanning else { return}
central.stopScan()
isScanning = false
log("停止扫描，共发现 \(devices.count) 个设备")
}

func toggleConnect(_ device: BLEDevice) {
if connectedID == device.id || connectingID == device.id {
disconnect()
return
}
guard let peripheral = peripherals[device.id] else {
log("找不到该设备引用，请重新扫描")
return
}
stopScan()
connectingID = device.id
log("连接 \(device.name) …")
central.connect(peripheral, options: nil)
}

func disconnect() {
if let p = connectedPeripheral {
central.cancelPeripheralConnection(p)
} else if let id = connectingID, let p = peripherals[id] {
central.cancelPeripheralConnection(p)
}
connectingID = nil
}

/// 重新读取已连接设备所有可读特征
func rereadAll() {
guard let p = connectedPeripheral, let svcs = p.services else {
log("尚未连接或服务未发现，无法读取")
return
}
var count = 0
for svc in svcs {
for ch in svc.characteristics ?? []
where ch.properties.contains(.read) {
p.readValue(for: ch)
count += 1
}
}
log("重新读取 \(count) 个可读特征")
}

func summaryText() -> String {
var lines = ["\(stateText)"]
for d in devices {
lines.append("\(d.name) RSSI=\(d.rssi) UUID=\(d.id.uuidString) " +
"服务=[\(d.serviceUUIDs.joined(separator: ","))] " +
"厂商数据=\(d.manufacturerHex) 可连接=\(d.connectable)")
}
if connectedID != nil {
lines.append("已连接服务/特征：")
for s in services {
lines.append("服务 \(s.uuid)")
for c in s.characteristics {
lines.append(" 特征 \(c.uuid) [\(c.properties)] = \(c.valueText)")
}
}
}
lines.append(contentsOf: logLines)
return lines.joined(separator: "\n")
}

// MARK: CBCentralManagerDelegate

func centralManagerDidUpdateState(_ central: CBCentralManager) {
switch central.state {
case .poweredOn:
stateText = "蓝牙已开启"
log("蓝牙已开启")
if devices.isEmpty && connectedID == nil && !isScanning {
startScan()
}
case .poweredOff:
stateText = "蓝牙已关闭，请在系统设置/控制中心打开"
isScanning = false
case .unauthorized:
stateText = "未授权蓝牙，请到 设置→W控车 打开蓝牙权限"
isScanning = false
case .unsupported:
stateText = "此设备不支持蓝牙低功耗"
isScanning = false
case .resetting:
stateText = "蓝牙重置中…"
case .unknown:
stateText = "蓝牙状态未知…"
@unknown default:
stateText = "蓝牙状态异常"
}
}

func centralManager(_ central: CBCentralManager,
didDiscover peripheral: CBPeripheral,
advertisementData: [String: Any],
rssi RSSI: NSNumber) {
peripherals[peripheral.identifier] = peripheral
let localName = advertisementData[CBAdvertisementDataLocalNameKey] as? String
let name = localName ?? peripheral.name ?? "未命名设备"
let svcUUIDs = (advertisementData[CBAdvertisementDataServiceUUIDsKey]
as? [CBUUID])?.map { $0.uuidString} ?? []
var mfrHex = ""
if let mfr = advertisementData[CBAdvertisementDataManufacturerDataKey] as? Data {
mfrHex = Self.hex(mfr, limit: 32)
}
let tx = (advertisementData[CBAdvertisementDataTxPowerLevelKey]
as? NSNumber)?.intValue
let connectable = (advertisementData[CBAdvertisementDataIsConnectable]
as? NSNumber)?.boolValue ?? false

let device = BLEDevice(id: peripheral.identifier, name: name,
rssi: RSSI.intValue, serviceUUIDs: svcUUIDs,
manufacturerHex: mfrHex, txPower: tx,
connectable: connectable, lastSeen: Date())
if let idx = devices.firstIndex(where: { $0.id == device.id}) {
devices[idx] = device
} else {
devices.append(device)
log("发现 \(name) RSSI=\(RSSI.intValue)" +
(svcUUIDs.isEmpty ? "" : " 服务=\(svcUUIDs.joined(separator: ","))"))
}
// 信号强的排前面，站在车旁时车辆广播通常最靠前
devices.sort { $0.rssi > $1.rssi}
}

func centralManager(_ central: CBCentralManager,
didConnect peripheral: CBPeripheral) {
connectingID = nil
connectedID = peripheral.identifier
connectedPeripheral = peripheral
peripheral.delegate = self
services = []
log("已连接 \(peripheral.name ?? peripheral.identifier.uuidString)，发现服务中…")
peripheral.discoverServices(nil)
}

func centralManager(_ central: CBCentralManager,
didFailToConnect peripheral: CBPeripheral,
error: Error?) {
connectingID = nil
log("连接失败：\(error?.localizedDescription ?? "未知错误")")
}

func centralManager(_ central: CBCentralManager,
didDisconnectPeripheral peripheral: CBPeripheral,
error: Error?) {
if connectedID == peripheral.identifier {
connectedID = nil
connectedPeripheral = nil
services = []
}
connectingID = nil
log("已断开 \(peripheral.name ?? peripheral.identifier.uuidString)" +
(error.map { "（\($0.localizedDescription)）"} ?? ""))
}

// MARK: CBPeripheralDelegate

func peripheral(_ peripheral: CBPeripheral,
didDiscoverServices error: Error?) {
if let error {
log("发现服务失败：\(error.localizedDescription)")
return
}
let svcs = peripheral.services ?? []
services = svcs.map { BLEServiceInfo(id: $0.uuid.uuidString,
uuid: $0.uuid.uuidString)}
log("发现 \(svcs.count) 个服务")
for svc in svcs {
peripheral.discoverCharacteristics(nil, for: svc)
}
}

func peripheral(_ peripheral: CBPeripheral,
didDiscoverCharacteristicsFor service: CBService,
error: Error?) {
if let error {
log("发现特征失败（\(service.uuid.uuidString)）：\(error.localizedDescription)")
return
}
let chars = service.characteristics ?? []
let infos = chars.map { ch in
BLECharacteristicInfo(
id: service.uuid.uuidString + "/" + ch.uuid.uuidString,
uuid: ch.uuid.uuidString,
properties: Self.propertyText(ch.properties),
readable: ch.properties.contains(.read))
}
if let idx = services.firstIndex(where: { $0.id == service.uuid.uuidString}) {
services[idx].characteristics = infos
}
log("服务 \(service.uuid.uuidString)：\(chars.count) 个特征，试读可读项…")
for ch in chars where ch.properties.contains(.read) {
peripheral.readValue(for: ch)
}
}

func peripheral(_ peripheral: CBPeripheral,
didUpdateValueFor characteristic: CBCharacteristic,
error: Error?) {
let svcUUID = characteristic.service?.uuid.uuidString ?? ""
let text: String
if let error {
text = "读取失败：\(error.localizedDescription)"
} else if let data = characteristic.value,!data.isEmpty {
let ascii = String(bytes: data, encoding: .utf8) ?? ""
let printable = !ascii.isEmpty && ascii.unicodeScalars.allSatisfy {
$0.value >= 0x20 && $0.value < 0x7F
}
text = Self.hex(data, limit: 64) + (printable ? " \"\(ascii)\"" : "")
} else {
text = "（空值）"
}
if let sIdx = services.firstIndex(where: { $0.id == svcUUID}),
let cIdx = services[sIdx].characteristics
.firstIndex(where: { $0.uuid == characteristic.uuid.uuidString}) {
services[sIdx].characteristics[cIdx].valueText = text
}
log("特征 \(characteristic.uuid.uuidString) = \(text)")
}

// MARK: 工具

static func hex(_ data: Data, limit: Int) -> String {
let bytes = Array(data.prefix(limit))
var s = bytes.map { String(format: "%02X", $0)}.joined(separator: " ")
if data.count > limit { s += " …（共\(data.count)字节）"}
return s
}

static func propertyText(_ p: CBCharacteristicProperties) -> String {
var parts: [String] = []
if p.contains(.read) { parts.append("读")}
if p.contains(.write) { parts.append("写")}
if p.contains(.writeWithoutResponse) { parts.append("写(无回)")}
if p.contains(.notify) { parts.append("通知")}
if p.contains(.indicate) { parts.append("指示")}
if p.contains(.broadcast) { parts.append("广播")}
if p.contains(.authenticatedSignedWrites) { parts.append("签名写")}
return parts.isEmpty ? "无" : parts.joined(separator: "/")
}
}

// MARK: - 页面

struct BluetoothScanPage: View {
@StateObject private var ble = BLEManager()
@State private var filter = ""
@State private var copied = false

private var filtered: [BLEDevice] {
let f = filter.trimmingCharacters(in: .whitespaces).lowercased()
guard !f.isEmpty else { return ble.devices}
return ble.devices.filter {
$0.name.lowercased().contains(f)
|| $0.id.uuidString.lowercased().contains(f)
|| $0.serviceUUIDs.contains { $0.lowercased().contains(f)}
}
}

var body: some View {
DetailPage(title: "蓝牙扫描") {
statusCard
sectionTitle("附近 BLE 设备（\(filtered.count)）")
TextField("按名称 / UUID 过滤", text: $filter)
.textFieldStyle(.roundedBorder)
.autocorrectionDisabled()
if filtered.isEmpty {
Text("还没扫到设备。站在车旁、确认手机蓝牙已打开，点「开始扫描」。车辆广播可能没有名字，信号最强（RSSI 接近 0）的往往就是车。")
.font(.subheadline).foregroundColor(Theme.ink3)
.fixedSize(horizontal: false, vertical: true)
} else {
VStack(spacing: 0) {
ForEach(Array(filtered.enumerated()), id: \.element.id) { idx, device in
if idx > 0 { menuDivider()}
deviceRow(device)
}
}.card()
}
if ble.connectedID != nil {
sectionTitle("已连接设备的服务 / 特征")
if ble.services.isEmpty {
Text("服务发现中…").foregroundColor(Theme.ink3)
} else {
VStack(alignment: .leading, spacing: 12) {
ForEach(ble.services) { svc in
serviceBlock(svc)
}
Button { ble.rereadAll()} label: {
Text("重新读取全部可读特征")
.frame(maxWidth: .infinity).padding(.vertical, 10)
}
.background(Theme.tile).cornerRadius(12)
.foregroundColor(Theme.mint)
}.card()
}
}
sectionTitle("日志")
VStack(alignment: .leading, spacing: 6) {
if ble.logLines.isEmpty {
Text("暂无日志").font(.caption).foregroundColor(Theme.ink3)
} else {
ForEach(Array(ble.logLines.enumerated()), id: \.offset) { _, line in
Text(line)
.font(.system(size: 11, design: .monospaced))
.foregroundColor(Theme.ink2)
.fixedSize(horizontal: false, vertical: true)
}
}
Button {
UIPasteboard.general.string = ble.summaryText()
copied = true
} label: {
Text(copied ? "已复制，粘贴发给 Muse 看" : "复制扫描结果")
.frame(maxWidth: .infinity).padding(.vertical, 10)
}
.background(Theme.tile).cornerRadius(12)
.foregroundColor(Theme.mint)
}.card()
Text("说明：这是蓝牙钥匙的探路验证页，只扫描、连接、读取，不发任何控制指令，不能解锁或启动车辆。官方蓝牙钥匙先别删，验证通了再往下做。")
.font(.footnote).foregroundColor(Theme.ink3)
.fixedSize(horizontal: false, vertical: true)
}
.onDisappear { ble.stopScan()}
}

private var statusCard: some View {
VStack(alignment: .leading, spacing: 12) {
HStack(spacing: 12) {
Image(systemName: "antenna.radiowaves.left.and.right")
.font(.system(size: 20)).foregroundColor(Theme.mint)
.frame(width: 44, height: 44)
.background(Theme.tile).cornerRadius(12)
VStack(alignment: .leading, spacing: 3) {
Text(ble.stateText).font(.body.weight(.medium))
Text(ble.isScanning ? "扫描中…信号实时更新"
: "点开始扫描，站在车旁效果最好")
.font(.caption).foregroundColor(Theme.ink3)
}
Spacer()
if ble.isScanning { ProgressView()}
}
Button {
if ble.isScanning { ble.stopScan()} else { ble.startScan()}
} label: {
Text(ble.isScanning ? "停止扫描" : "开始扫描")
.frame(maxWidth: .infinity).padding(.vertical, 12)
}
.background(ble.isScanning ? Theme.tile : Theme.mint)
.cornerRadius(14)
.foregroundColor(ble.isScanning ? Theme.ink : .white)
}.card()
}

private func deviceRow(_ device: BLEDevice) -> some View {
let isConnected = ble.connectedID == device.id
let isConnecting = ble.connectingID == device.id
return Button { ble.toggleConnect(device)} label: {
HStack(alignment: .top, spacing: 12) {
VStack(alignment: .leading, spacing: 4) {
HStack(spacing: 8) {
Text(device.name)
.font(.body.weight(.medium))
.foregroundColor(Theme.ink)
.lineLimit(1)
if isConnected {
Text("已连接").font(.caption2.weight(.semibold))
.padding(.horizontal, 7).padding(.vertical, 2)
.background(Theme.mint).foregroundColor(.white)
.cornerRadius(8)
} else if isConnecting {
Text("连接中…").font(.caption2)
.foregroundColor(Theme.ink3)
}
}
Text(device.id.uuidString)
.font(.system(size: 10, design: .monospaced))
.foregroundColor(Theme.ink3).lineLimit(1)
if !device.serviceUUIDs.isEmpty {
Text("服务：\(device.serviceUUIDs.joined(separator: ", "))")
.font(.caption2).foregroundColor(Theme.ink2)
.fixedSize(horizontal: false, vertical: true)
}
if !device.manufacturerHex.isEmpty {
Text("厂商数据：\(device.manufacturerHex)")
.font(.system(size: 10, design: .monospaced))
.foregroundColor(Theme.ink3)
.fixedSize(horizontal: false, vertical: true)
}
Text(device.connectable ? "可连接 · 点按连接试读"
: "广播不可连接（仅广播）")
.font(.caption2).foregroundColor(Theme.ink3)
}
Spacer()
VStack(spacing: 2) {
Text("\(device.rssi)")
.font(.system(size: 18, weight: .semibold, design: .rounded))
.foregroundColor(rssiColor(device.rssi))
Text("dBm").font(.caption2).foregroundColor(Theme.ink3)
}
}.padding(.vertical, 10)
.contentShape(Rectangle())
}
.buttonStyle(.plain)
}

private func serviceBlock(_ svc: BLEServiceInfo) -> some View {
VStack(alignment: .leading, spacing: 6) {
Text("服务 \(svc.uuid)")
.font(.system(size: 12, weight: .semibold, design: .monospaced))
.foregroundColor(Theme.ink)
.fixedSize(horizontal: false, vertical: true)
if svc.characteristics.isEmpty {
Text(" 特征发现中…").font(.caption).foregroundColor(Theme.ink3)
}
ForEach(svc.characteristics) { ch in
VStack(alignment: .leading, spacing: 2) {
Text("特征 \(ch.uuid) [\(ch.properties)]")
.font(.system(size: 11, design: .monospaced))
.foregroundColor(Theme.ink2)
.fixedSize(horizontal: false, vertical: true)
Text(ch.valueText)
.font(.system(size: 11, design: .monospaced))
.foregroundColor(Theme.mint)
.fixedSize(horizontal: false, vertical: true)
}.padding(.leading, 10)
}
}
}

private func rssiColor(_ rssi: Int) -> Color {
if rssi >= -60 { return Theme.ok}
if rssi >= -80 { return Theme.mint}
return Theme.ink3
}
}
