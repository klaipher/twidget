import CoreFoundation

// `Int(x)` ends the test run when a floating-point x is NaN, infinite or does not fit. This conversion does not: NaN gives 0, a
// value outside the type gives the nearest one the type has. Inside the range the result is the same as `Int(x)`.

extension Int {
    init(saturating value: Double) {
        self = value >= 0x1p63 ? .max : value <= -0x1p63 ? .min : value.isNaN ? 0 : Int(value)
    }

    init(saturating value: Float) {
        self.init(saturating: Double(value))
    }

    init(saturating value: CGFloat) {
        self.init(saturating: Double(value))
    }
}
