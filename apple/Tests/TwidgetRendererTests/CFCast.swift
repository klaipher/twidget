import CoreGraphics
import Foundation

// `value as? CGImage` does not compile and `value as! CGImage` accepts any object or ends the process: compare the type identifier.
func cfCast(_ value: Any?, to type: CGImage.Type) -> CGImage? {
    guard let value else { return nil }
    let object = value as AnyObject
    guard CFGetTypeID(object) == CGImage.typeID else { return nil }
    return unsafe unsafeDowncast(object, to: CGImage.self)
}
