// Prints macOS thermal state and temperature sensors. No sudo needed.
// Temperatures use Apple's private IOHIDEventSystem calls (Apple silicon),
// so a future macOS could stop answering; then only "thermal" is printed.
import Foundation
import IOKit

@_silgen_name("IOHIDEventSystemClientCreate")
func clientCreate(_ allocator: CFAllocator?) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventSystemClientSetMatching")
func setMatching(_ client: AnyObject, _ matching: CFDictionary) -> Int32
@_silgen_name("IOHIDEventSystemClientCopyServices")
func copyServices(_ client: AnyObject) -> Unmanaged<CFArray>?
@_silgen_name("IOHIDServiceClientCopyProperty")
func copyProperty(_ service: AnyObject, _ key: CFString) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDServiceClientCopyEvent")
func copyEvent(_ service: AnyObject, _ type: Int64, _ options: Int32, _ time: Int64) -> Unmanaged<AnyObject>?
@_silgen_name("IOHIDEventGetFloatValue")
func floatValue(_ event: AnyObject, _ field: Int32) -> Double

let state: String
switch ProcessInfo.processInfo.thermalState {
case .nominal: state = "nominal"
case .fair: state = "fair"
case .serious: state = "serious"
case .critical: state = "critical"
@unknown default: state = "unknown"
}
print("thermal \(state)")

let temperatureType: Int64 = 15
if let client = clientCreate(kCFAllocatorDefault)?.takeRetainedValue() {
    // Apple vendor usage page, temperature sensor usage.
    _ = setMatching(client, ["PrimaryUsagePage": 0xff00, "PrimaryUsage": 5] as CFDictionary)
    let services = copyServices(client)?.takeRetainedValue() as [AnyObject]? ?? []
    var chip: [Double] = [], ssd: [Double] = [], battery: [Double] = []
    for service in services {
        guard let name = copyProperty(service, "Product" as CFString)?.takeRetainedValue() as? String,
              let event = copyEvent(service, temperatureType, 0, 0)?.takeRetainedValue()
        else { continue }
        let celsius = floatValue(event, Int32(temperatureType << 16))
        guard celsius > 0, celsius < 130 else { continue }
        if name.contains("tdie") { chip.append(celsius) }
        else if name.contains("NAND") { ssd.append(celsius) }
        else if name.contains("battery") { battery.append(celsius) }
    }
    func average(_ v: [Double]) -> Double { v.reduce(0, +) / Double(v.count) }
    if let hottest = chip.max() {
        print(String(format: "chip %.0f %.0f", hottest, average(chip)))
    }
    if let hottest = ssd.max() { print(String(format: "ssd %.0f", hottest)) }
    if !battery.isEmpty { print(String(format: "battery %.0f", average(battery))) }
}
