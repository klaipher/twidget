import Foundation
import LiteHTML

extension LHDocument {
    func idBounds(transformed: Bool = false, lineBoxes: Bool = false) -> [Int: CGRect] {
        let data = keyedBounds(byAttribute: WidgetDOM.idAttribute, transformed: transformed, lineBoxes: lineBoxes)
        return unsafe data.withUnsafeBytes { raw in
            let records = unsafe raw.bindMemory(to: LHKeyedRect.self)
            var result = [Int: CGRect](minimumCapacity: records.count)
            for unsafe record in unsafe records {
                result[record.key] = record.rect
            }
            return result
        }
    }
}
