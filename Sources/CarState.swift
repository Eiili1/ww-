import Foundation

/// 车况解析。状态码语义来自安卓版 4.4.0 逆向：
/// S4/S3 门锁、S49-S52 座椅档位、S84 方向盘加热开关、
/// S42/S46/S43/S44 逐门、S74-S77 逐窗、S39 后备箱
/// （2026-12-20 Yard 实车探针向导逐个开关对照确认）、S80 空调、S67 档位、S116/S112 哨兵、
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
    /// 逐门开合（主驾/副驾/左后/右后），探针确认 S42/S46/S43/S44=1 为开
    var doorOpen: [Bool?] = [nil, nil, nil, nil]
    /// 逐窗开合（主驾/副驾/左后/右后），探针确认 S74/S75/S76/S77；
    /// 对应车门打开时该码也会变 1（门窗共用），此时窗状态不可知记 nil
    var windowOpenEach: [Bool?] = [nil, nil, nil, nil]
    /// 后备箱云端状态，探针确认 S39=1 为开；nil=未上报
    var trunkOpenCloud: Bool?
    var acOn: Bool?
    /// 云端空调码 S80 原始值（原始状态页明示核码用）
    var acS80: String?
    /// 空调设定温度/舒适档位真值（服务端上报时才有，nil=未上报，不覆盖本机值）
    var acSetTemp: Double?
    var wheelHeatLevel: Int?
    var seatHeatDriver: Int?
    var seatHeatPassenger: Int?
    var seatVentDriver: Int?
    var seatVentPassenger: Int?
    var sentryOn: Bool?
    var charging: Bool?
    var plugged: Bool?
    var chargeVoltage: Double?
    /// 有效充电功率：上报功率优先，为 0 时用 |电流|×电压估算
    var effectivePowerKw: Double?
    var powerEstimated = false
    var chargePowerKw: Double?
    /// 需求功率 kW（官方充电中心「需求功率」）：云端 chrgDmPwr，
    /// 与实时功率分开解析，不拿需求冒充实时；没上报为 nil。
    var chargeDemandKw: Double?
    var chargeLeftMin: Double?
    var tireText: String?
    var tiresKpa: [Double?] = [nil, nil, nil, nil]  // LF RF LB RB，kPa
    var chargeLimit: Double?
    var batteryTemp: Double?
    var chargeCurrent: Double?
    var latitude: Double?
    var longitude: Double?
    var updatedText: String?
    /// 车辆数据上报时间（statusDataSendTime 解析）；nil=服务端没给/解析不出，
    /// 锁状态按「不确定」处理，不拿抓取时间冒充车辆上报时间。
    var reportedAt: Date?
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
        s.chargePowerKw = num(["chrgDchaPwrDisp", "chargingPower", "chargePower"])
        s.chargeDemandKw = num(["chrgDmPwr", "chrgDemandPwr",
                                "demandPower", "chargeDemandPower"])
        s.chargeLeftMin = num(["chargingleft", "chargeLeftTime", "remainingChargeTime"])

        // 门锁：S4=0 已锁 / S4=1 未锁；无 S4 时看 S3。
        // S49-S52 旧版误当四门门锁兜底，2026-12-22 探针证实是座椅
        // 档位（全关全 4、开哪项哪码变档位），已撤该兜底防误判锁状态。
        let s4 = str(["S4"]), s3 = str(["S3"])
        if s4 == "0" { s.locked = true }
        else if s4 == "1" { s.locked = false }
        else if !s3.isEmpty { s.locked = (s3 == "0") }

        // 逐门/逐窗/后备箱（2026-12-20 实车探针：基准全关，
        // 一次只动一个部件对照）：主驾门 S42、副驾门 S46、左后门 S43、
        // 右后门 S44，=1 为开；后备箱 S39=1 为开。
        // S74-S77 与四窗一一对应（主驾窗降一半只有 S74 变），但开对应
        // 车门时该码也变 1——门窗共用一个「开口」码。消歧：车门关着
        // 且码=1 才是窗开；车门开着时窗开没开云端分不清，记 nil 不猜，
        // 关门后若窗还开着码仍为 1，届时再判定为窗开。
        let doorCodes = ["S42", "S46", "S43", "S44"]
        let winCodes = ["S74", "S75", "S76", "S77"]
        for i in 0..<4 {
            let d = str([doorCodes[i]])
            if !d.isEmpty { s.doorOpen[i] = (d == "1") }
            let w = str([winCodes[i]])
            if !w.isEmpty {
                s.windowOpenEach[i] = s.doorOpen[i] == true ? nil : (w == "1")
            }
        }
        // 车窗总状态 = 任一逐窗判定为开（旧口径漏 S74 主驾窗且会把
        // 开门误判成开窗，已改）
        let winVals = s.windowOpenEach.compactMap { $0 }
        if !winVals.isEmpty { s.windowOpen = winVals.contains(true) }
        let s39 = str(["S39"])
        if !s39.isEmpty { s.trunkOpenCloud = (s39 == "1") }

        // 空调只看 S80=1 开。S67 是档位码（研究已核实），
        // 以前无 S80 时拿 S67 兜底空调会把档位值误判成空调开关，已撤。
        let s80 = str(["S80"])
        if !s80.isEmpty { s.acOn = (s80 == "1"); s.acS80 = s80 }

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
        if !t.isEmpty {
            s.updatedText = t
            s.reportedAt = parseReportTime(t)
        }

        // 舒适状态真值：具名字段（顶层或嵌套对象里都找，键名归一化比对）。
        // 北汽 status 树主要是 S 码，座椅/方向盘 S 码语义未公开核实，不猜；
        // 解析不到时保持 nil，界面用本机持久化的下发档位，原始码页可校准。
        var pairs: [(String, Any)] = []
        func collect(_ obj: Any?) {
            if let dict = obj as? [String: Any] {
                for (k, v) in dict { pairs.append((k, v)); collect(v) }
            } else if let arr = obj as? [Any] {
                for v in arr { collect(v) }
            }
        }
        collect(json)
        func norm(_ k: String) -> String {
            k.lowercased().filter { $0.isLetter || $0.isNumber }
        }
        func namedLevel(_ names: [String]) -> Int? {
            let wanted = Set(names.map(norm))
            for (k, v) in pairs where wanted.contains(norm(k)) {
                if let d = anyDouble(v) {
                    let n = Int(d.rounded())
                    if n == 4 { return 0 }          // 指令侧关=4，上报同口径时归一
                    if (0...3).contains(n) { return n }
                }
            }
            return nil
        }
        // 设定温度真值 S48（2026-12-22 Yard 原始状态实证：车上 27.5℃
        // 时 S48=27.5，半度步进）；具名字段兜底。旧版没请求 S48，
        // 界面只能显示本机下发值、与车上对不上。
        if let t = anyDouble(deepFind(json, keys: ["S48"]))
            ?? num(["acSetTemp", "targetTemperature", "setTemperature",
                    "airConditionTemp", "hvacTemp", "acTemperature",
                    "targetTemp", "setTemp"]),
           t >= 16, t <= 33 {
            s.acSetTemp = t
        }
        s.wheelHeatLevel = namedLevel(["wheelHeat", "wheelHeatLevel",
            "steeringWheelHeat", "steeringWheelHeatLevel", "futureWheelHeat"])
        s.seatHeatDriver = namedLevel(["seatHeatDriver", "driverSeatHeat",
            "leftSeatHeat", "seatHeatLeft", "driverSeatHeating"])
        s.seatHeatPassenger = namedLevel(["seatHeatPassenger", "passengerSeatHeat",
            "rightSeatHeat", "seatHeatRight", "passengerSeatHeating"])
        s.seatVentDriver = namedLevel(["seatVentDriver", "driverSeatVent",
            "leftSeatVent", "seatVentLeft", "driverSeatVentilation", "leftSeatWind"])
        s.seatVentPassenger = namedLevel(["seatVentPassenger", "passengerSeatVent",
            "rightSeatVent", "seatVentRight", "passengerSeatVentilation", "rightSeatWind"])
        // 座椅/方向盘云端真值（2026-12-22 Yard 五组探针实证）：
        // 全关 S49=S50=S51=S52=4、S84=0；副驾加热 3 档 S49=3；
        // 主驾通风 3 档 S52=3；车机主驾加热 1 档 S51=1；
        // 方向盘加热 S84=1。推断 S51 主驾加热/S49 副驾加热/
        // S52 主驾通风/S50 副驾通风，值 1-3 档位、4 关；
        // S84 只报方向盘加热开关（档位未知，开记 1，界面保留本机更高档）。
        func codeLevel(_ key: String) -> Int? {
            let v = str([key])
            if v == "4" { return 0 }
            if let n = Int(v), (1...3).contains(n) { return n }
            return nil
        }
        if let v = codeLevel("S51") { s.seatHeatDriver = v }
        if let v = codeLevel("S49") { s.seatHeatPassenger = v }
        if let v = codeLevel("S52") { s.seatVentDriver = v }
        if let v = codeLevel("S50") { s.seatVentPassenger = v }
        let s84 = str(["S84"])
        if s84 == "1" { s.wheelHeatLevel = 1 }
        else if s84 == "0" { s.wheelHeatLevel = 0 }

        // 原始状态码：status 整棵树里所有 S 码全量展示（按编号排序），
        // 方便实车对照校准座椅/方向盘等未核实语义；没拿到整棵树时退回已知码。
        var sCodes: [Int: String] = [:]
        for (k, v) in pairs {
            guard k.hasPrefix("S"), let n = Int(k.dropFirst()), sCodes[n] == nil
            else { continue }
            if let dict = v as? [String: Any],
               let data = try? JSONSerialization.data(withJSONObject: dict),
               let text = String(data: data, encoding: .utf8) {
                sCodes[n] = text
            } else {
                let text = anyText(v).trimmingCharacters(in: .whitespaces)
                if !text.isEmpty { sCodes[n] = text }
            }
        }
        if sCodes.count > 8 {
            s.rawStatus = sCodes.keys.sorted()
                .map { "S\($0)=\(sCodes[$0] ?? "-")" }
                .joined(separator: " ")
        } else {
            s.rawStatus = ["S3", "S4", "S47", "S49", "S50", "S51", "S52", "S67",
                           "S75", "S76", "S77", "S80", "S89", "S105", "S109", "S116", "S128"]
                .map { "\($0)=\(str([$0]).isEmpty ? "-" : str([$0]))" }
                .joined(separator: " ")
        }
        return s
    }

    /// 解析车辆上报时间：兼容 "yyyy-MM-dd HH:mm:ss"、斜杠/ISO8601、
    /// 纯数字 epoch 秒/毫秒。解析不出返回 nil（上层按状态不确定处理）。
    static func parseReportTime(_ text: String) -> Date? {
        let t = text.trimmingCharacters(in: .whitespaces)
        if let n = Double(t), n > 0 {
            // 毫秒 epoch 约 1.7e12，秒 epoch 约 1.7e9
            return Date(timeIntervalSince1970: n > 1e11 ? n / 1000 : n)
        }
        let fmts = ["yyyy-MM-dd HH:mm:ss", "yyyy/MM/dd HH:mm:ss",
                    "yyyy-MM-dd'T'HH:mm:ss", "yyyy-MM-dd HH:mm"]
        for f in fmts {
            let df = DateFormatter()
            df.locale = Locale(identifier: "en_US_POSIX")
            df.timeZone = TimeZone(identifier: "Asia/Shanghai")
            df.dateFormat = f
            if let d = df.date(from: t) { return d }
        }
        let iso = ISO8601DateFormatter()
        return iso.date(from: t)
    }
}
