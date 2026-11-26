import SystemConfiguration

enum SCDynamicStoreHelper {
    static func localHostName() -> String? {
        SCDynamicStoreCopyLocalHostName(nil) as String?
    }
}
