import CoreGraphics
import Foundation

// 只读兼容 1.0.x / 1.1.0 留下的记录。新会话没有厂商、型号白名单。
enum LegacyDisplay {
    static let marker = ConfigStore.dir.appendingPathComponent("V104-recovery.json")
    private struct Ticket: Decodable {
        let id: CGDirectDisplayID
        let serial: UInt32
        let width: Int, height: Int, pixelsX: Int, pixelsY: Int
        let hz: Double
        let nonce: String
    }
    static func read() -> NativeLayout? {
        guard let data = try? Data(contentsOf: marker), let t = try? JSONDecoder().decode(Ticket.self, from: data)
        else { return nil }
        let key = ScreenIdentity(id: t.id, uuid: nil, vendor: 0x843, model: 0x104, serial: t.serial)
        let old = NativeScreen(
            key: key, label: "HDP-V104", kind: .external,
            mode: ScreenMode(
                width: t.width, height: t.height, pixelsX: t.pixelsX, pixelsY: t.pixelsY,
                hz: t.hz, modeID: nil), x: 0, y: 0)
        let layout = NativeLayout(nonce: t.nonce, screens: [old])
        return layout.valid ? layout : nil
    }
    static func wasSingleDisplay(_ data: Data) -> Bool {
        // 旧版只处理单屏，移除虚拟屏后唯一的显示器自然位于原点。旧文件缺少身份，不再按编号改布局。
        guard let origins = try? JSONDecoder().decode([String: [Double]].self, from: data), origins.count == 1,
            let entry = origins.first, UInt32(entry.key) != nil
        else { return false }
        return entry.value.count == 2
    }
}
