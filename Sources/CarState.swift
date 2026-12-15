import Foundation

/// 车况解析。状态码语义来自安卓版 4.4.0 逆向：
/// S4/S3/S49-S52 门锁、S75-S77 车窗、S80/S67 空调、S116/S112 哨兵、
/// S47/S89/S109 充电。个别码换车型可能不准，原始值在详情里可见。
struct CarState: Codable {
    var soc: Double?
    var rangeKm: Double?
    var odoKm: Double?
    var insideTemp: Double?
    var outsideTemp: Double?
    var speedKmh: Double?
    var locked: Bool?
    var windowOpen: Bool?
    var acOn: Bool?
    var sentryOn: Bool?
    var charging: Bool?
    var plugged: Bool?
    var chargeVoltage: Double?
    /// 有效充电功率：上报功率优先，为 0 时用 |电流|×电压估算
    var effectivePowerKw: Double?
    var powerEstimated = false
    var chargePowerKw: Double?
    var chargeLeftMin: Double?
    var tireText: String?
    var tiresKpa: [Double?] = [nil, nil, nil, nil]  // LF RF LB RB，kPa
    var chargeLimit: Double?
    var batteryTemp: Double?
    var chargeCurrent: Double?
    var latitude: Double?
    var longitude: Double?
    var updatedText: String?
    var rawStatus: String = ""

    static func parse(_ json: [String: Any]?) -> CarState {
        var s = CarState()
        guard let json = json else { return s }
        func num(_ keys: [String]) -> Double? { anyDouble(deepFind(json, keys: keys)) }
        func str(_ keys: [String]) -> String {
            anyText(deepFind(json, keys: keys)).trimmingCharacters(in: .whitespaces)
        }

        s.soc = num(["soc", "batterySoc", "batteryPercent"])
        if let v = s.soc, v > 0, v <= 1 { s.soc = v * 100 }
        s.rangeKm = num(["limitedDriving", "remainingRange", "range", "autonomie"])
        s.odoKm = num(["kmTotal", "totalMileage", "odometer"])
        s.insideTemp = num(["insideTemperature", "interiorTemperature"])
        s.outsideTemp = num(["outsideTemperature", "outTemperature", "outsideTemp", "exteriorTemperature"])
        if s.outsideTemp == 0 { s.outsideTemp = nil }  // 服务端无数据时回 0，不显示假 0
        s.speedKmh = num(["vehSpd", "speed"])
        s.chargePowerKw = num(["chrgDchaPwrDisp", "chrgDmPwr", "chargingPower", "chargePower"])
        s.chargeLeftMin = num(["chargingleft", "chargeLeftTime", "remainingChargeTime"])

        // 门锁：S4=0 已锁 / S4=1 未锁；无 S4 时看 S3，再看四门 S49-S52 全 4
        let s4 = str(["S4"]), s3 = str(["S3"])
        if s4 == "0" { s.locked = true }
        else if s4 == "1" { s.locked = false }
        else if !s3.isEmpty { s.locked = (s3 == "0") }
        else {
            let doors = ["S49", "S50", "S51", "S52"].map { str([$0]) }.filter { !$0.isEmpty }
            if !doors.isEmpty { s.locked = doors.allSatisfy { $0 == "4" } }
        }

        // 车窗 S75/S76/S77：任一为 1 视为开
        let wins = ["S75", "S76", "S77"].map { str([$0]) }.filter { !$0.isEmpty }
        if !wins.isEmpty { s.windowOpen = wins.contains("1") }

        // 空调 S80=1 开；无 S80 看 S67
        let s80 = str(["S80"]), s67 = str(["S67"])
        if !s80.isEmpty { s.acOn = (s80 == "1") }
        else if !s67.isEmpty { s.acOn = (s67 == "1") }

        // 哨兵 S116=3 开；否则看 S112.sms.ot=1
        let s116 = str(["S116"])
        if s116 == "3" { s.sentryOn = true }
        else if !s116.isEmpty || deepFind(json, keys: ["S112"]) != nil {
            var on = false
            if let s112 = deepFind(json, keys: ["S112"]) as? [String: Any],
               let sms = s112["sms"] as? [String: Any] {
                on = anyText(sms["ot"]) == "1"
            }
            s.sentryOn = on
        }

        s.chargeCurrent = num(["current", "chargeCurrent", "batteryCurrent",
                               "packCurrent", "chrgCurrent", "chrgCurrentDisp"])
        // 充电状态（核对安卓版 ChargeCache/HomeBinder）：
        // S47=充电上限SOC，S89=插枪(>=1已插)，S109=电池温度兜底。
        // 旧逻辑把 S47 非零当充电中，导致上限 90% 时永远显示充电中、功率却为 0。
        // 安卓版判定：功率>0 或电流>0 才算充电中。
        let s47 = anyDouble(deepFind(json, keys: ["S47"]))
        if let v = s47, v >= 0, v <= 100 { s.chargeLimit = v }
        let s89 = str(["S89"])
        if !s89.isEmpty { s.plugged = (anyDouble(deepFind(json, keys: ["S89"])) ?? 0) >= 1 }
        s.chargeVoltage = num(["batteryVoltage", "packVoltage", "totalVoltage",
                               "hvVoltage", "battVolt", "chrgVoltage", "voltage"])
        if let v = s.chargeVoltage, v <= 0 { s.chargeVoltage = nil }
        let rawPower = s.chargePowerKw ?? 0
        let rawCurrent = s.chargeCurrent ?? 0
        if rawPower != 0 {
            s.effectivePowerKw = abs(rawPower)
        } else if rawCurrent != 0 {
            // 功率为 0 用电流×电压估算；电压没上报时按 400V 平台估算并注明
            s.effectivePowerKw = abs(rawCurrent) * (s.chargeVoltage ?? 400) / 1000
            s.powerEstimated = true
        }
        if s.effectivePowerKw != nil || s.plugged != nil {
            s.charging = (s.effectivePowerKw ?? 0) > 0.05
        }

        // 胎压：status.S105 每轮是嵌套对象 {TPV: 227}（安卓 l0 逻辑），
        // 也兼容直接数值/字符串；值<10 视为 bar 转 kPa
        if let s105 = deepFind(json, keys: ["S105"]) as? [String: Any] {
            func tireVal(_ key: String) -> Double? {
                var v: Any? = s105[key] ?? s105[key.lowercased()]
                if let dict = v as? [String: Any] {
                    v = dict["TPV"] ?? dict["tpv"] ?? dict["value"]
                }
                guard var d = anyDouble(v), d > 0 else { return nil }
                if d < 10 { d *= 100 }
                return d
            }
            s.tiresKpa = ["LF", "RF", "LB", "RB"].map(tireVal)
            if s.tiresKpa.allSatisfy({ $0 != nil }) {
                s.tireText = s.tiresKpa.map { String(format: "%.2f", $0! / 100) }
                    .joined(separator: " / ")
            }
        }
        if s.chargeLimit == nil {
            s.chargeLimit = num(["maxSocPercent", "chrgLimitSoc", "socLimit",
                                 "chargeLimitSoc", "chargeLimit", "chargingLimit", "targetSoc"])
        }
        s.batteryTemp = num(["minBatteryTemp", "minBattTemp", "batteryMinTemp",
                             "battTempMin", "batteryTemperature", "battTemp", "packTemperature"])
        if s.batteryTemp == nil || s.batteryTemp == 0 {
            s.batteryTemp = anyDouble(deepFind(json, keys: ["S109"]))  // 安卓版兜底
        }
        if s.tireText == nil {
            var tires: [String] = []
            for k in ["tirePressureLF", "tirePressureRF", "tirePressureLR", "tirePressureRR"] {
                let v = str([k])
                if !v.isEmpty && v != "0" { tires.append(v) }
            }
            if tires.count >= 4 { s.tireText = tires.prefix(4).joined(separator: " / ") }
        }

        // 位置 gps
        if let gps = deepFind(json, keys: ["gps"]) as? [String: Any] {
            s.latitude = anyDouble(deepFind(gps, keys: ["lat", "latitude"]))
            s.longitude = anyDouble(deepFind(gps, keys: ["lon", "lng", "longitude"]))
        }
        s.latitude = s.latitude ?? num(["latitude", "lat"])
        s.longitude = s.longitude ?? num(["longitude", "lon", "lng"])
        // gps 坐标为经纬度×1e6（安卓版除 1000000），超范围才除
        if let v = s.latitude, abs(v) > 90 { s.latitude = v / 1_000_000 }
        if let v = s.longitude, abs(v) > 180 { s.longitude = v / 1_000_000 }
        if s.latitude == 0 && s.longitude == 0 { s.latitude = nil; s.longitude = nil }

        let t = str(["statusDataSendTime", "updateTime", "reportTime"])
        if !t.isEmpty { s.updatedText = t }

        // 原始状态码，方便实车校准
        s.rawStatus = ["S3", "S4", "S47", "S49", "S50", "S51", "S52", "S67",
                       "S75", "S76", "S77", "S80", "S89", "S105", "S109", "S116", "S128"]
            .map { "\($0)=\(str([$0]).isEmpty ? "-" : str([$0]))" }
            .joined(separator: " ")
        return s
    }
}
