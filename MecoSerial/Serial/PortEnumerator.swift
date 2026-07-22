import Foundation
import IOKit
import IOKit.serial
import IOKit.usb

@MainActor
final class PortEnumerator: ObservableObject {
    @Published private(set) var ports: [SerialPort] = []

    private var notificationPort: IONotificationPortRef?
    private var addedIterator: io_iterator_t = 0
    private var removedIterator: io_iterator_t = 0

    init() {
        refresh()
        startObserving()
    }

    func refresh() {
        ports = Self.discoverAvailablePorts()
    }

    nonisolated static func discoverAvailablePorts() -> [SerialPort] {
        discoverPorts().sorted {
            $0.displayName.localizedCaseInsensitiveCompare($1.displayName) == .orderedAscending
        }
    }

    private func startObserving() {
        notificationPort = IONotificationPortCreate(kIOMainPortDefault)
        guard let notificationPort else { return }

        let runLoopSource = IONotificationPortGetRunLoopSource(notificationPort).takeUnretainedValue()
        CFRunLoopAddSource(CFRunLoopGetMain(), runLoopSource, .commonModes)

        let selfPointer = Unmanaged.passUnretained(self).toOpaque()

        let matching = IOServiceMatching(kIOSerialBSDServiceValue)
        IOServiceAddMatchingNotification(
            notificationPort,
            kIOMatchedNotification,
            matching,
            { refcon, iterator in
                guard let refcon else { return }
                let enumerator = Unmanaged<PortEnumerator>.fromOpaque(refcon).takeUnretainedValue()
                Task { @MainActor in
                    enumerator.refresh()
                }
                drainIterator(iterator)
            },
            selfPointer,
            &addedIterator
        )
        drainIterator(addedIterator)

        let removalMatching = IOServiceMatching(kIOSerialBSDServiceValue)
        IOServiceAddMatchingNotification(
            notificationPort,
            kIOTerminatedNotification,
            removalMatching,
            { refcon, iterator in
                guard let refcon else { return }
                let enumerator = Unmanaged<PortEnumerator>.fromOpaque(refcon).takeUnretainedValue()
                Task { @MainActor in
                    enumerator.refresh()
                }
                drainIterator(iterator)
            },
            selfPointer,
            &removedIterator
        )
        drainIterator(removedIterator)
    }

    nonisolated private static func discoverPorts() -> [SerialPort] {
        var ports: [SerialPort] = []
        let matching = IOServiceMatching(kIOSerialBSDServiceValue)
        var iterator: io_iterator_t = 0

        guard IOServiceGetMatchingServices(kIOMainPortDefault, matching, &iterator) == KERN_SUCCESS else {
            return []
        }
        defer { IOObjectRelease(iterator) }

        while case let service = IOIteratorNext(iterator), service != 0 {
            defer { IOObjectRelease(service) }
            if let port = makePort(from: service) {
                ports.append(port)
            }
        }

        return ports
    }

    nonisolated private static func makePort(from service: io_object_t) -> SerialPort? {
        guard
            let path = copyStringProperty(service, key: kIOCalloutDeviceKey as String),
            path.hasPrefix("/dev/cu.")
        else {
            return nil
        }

        let name = copyStringProperty(service, key: kIOTTYDeviceKey as String) ?? (path as NSString).lastPathComponent
        let usbInfo = usbMetadata(for: service)
        let transport = classifyTransport(
            path: path,
            name: name,
            hasUSBParent: usbInfo.hasUSBParent
        )

        return SerialPort(
            id: path,
            path: path,
            name: name,
            transport: transport,
            vendorID: usbInfo.vendorID,
            productID: usbInfo.productID,
            manufacturer: usbInfo.manufacturer,
            productName: usbInfo.productName
        )
    }

    nonisolated private static func classifyTransport(path: String, name: String, hasUSBParent: Bool) -> SerialTransport {
        let haystack = "\(path) \(name)".lowercased()
        if haystack.contains("bluetooth") || haystack.contains("-bth") || haystack.contains("bth-") {
            return .bluetooth
        }
        if hasUSBParent || haystack.contains("usb") {
            return .usb
        }
        // Non-USB serial ports on macOS are typically Bluetooth RFCOMM devices.
        return .bluetooth
    }

    nonisolated private static func usbMetadata(for service: io_object_t) -> (
        hasUSBParent: Bool,
        vendorID: UInt16?,
        productID: UInt16?,
        manufacturer: String?,
        productName: String?
    ) {
        guard let usbDevice = findParentUSBDevice(service) else {
            return (false, nil, nil, nil, nil)
        }
        defer { IOObjectRelease(usbDevice) }

        let vendorID = copyIntProperty(usbDevice, key: kUSBVendorID as String).map { UInt16($0) }
        let productID = copyIntProperty(usbDevice, key: kUSBProductID as String).map { UInt16($0) }
        let manufacturer = copyStringProperty(usbDevice, key: kUSBVendorString as String)
        let productName = copyStringProperty(usbDevice, key: kUSBProductString as String)

        return (true, vendorID, productID, manufacturer, productName)
    }

    nonisolated private static func findParentUSBDevice(_ service: io_object_t) -> io_object_t? {
        var current = service
        IOObjectRetain(current)

        while true {
            if IOObjectConformsTo(current, kIOUSBDeviceClassName) != 0 {
                return current
            }

            var parent: io_object_t = 0
            let result = IORegistryEntryGetParentEntry(current, kIOServicePlane, &parent)
            IOObjectRelease(current)

            guard result == KERN_SUCCESS, parent != 0 else {
                return nil
            }

            current = parent
        }
    }

    nonisolated private static func copyStringProperty(_ object: io_object_t, key: String) -> String? {
        guard
            let value = IORegistryEntryCreateCFProperty(object, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        else {
            return nil
        }

        if let string = value as? String {
            return string
        }
        if let data = value as? Data, let string = String(data: data, encoding: .utf8) {
            return string
        }
        return nil
    }

    nonisolated private static func copyIntProperty(_ object: io_object_t, key: String) -> Int? {
        guard
            let value = IORegistryEntryCreateCFProperty(object, key as CFString, kCFAllocatorDefault, 0)?.takeRetainedValue()
        else {
            return nil
        }

        switch value {
        case let number as NSNumber:
            return number.intValue
        case let int as Int:
            return int
        default:
            return nil
        }
    }
}

private func drainIterator(_ iterator: io_iterator_t) {
    while case let service = IOIteratorNext(iterator), service != 0 {
        IOObjectRelease(service)
    }
}
