import Foundation
import Security

enum Credentials {
    private static func key(_ civit:Bool) -> [String:Any] {
        [kSecClass as String:kSecClassGenericPassword,
         kSecAttrService as String:Bundle.main.bundleIdentifier ?? "HotModel",
         kSecAttrAccount as String:civit ? "civitai.com" : "huggingface.co"]
    }
    static func read(civit:Bool = false) -> String? {
        var query = key(civit)
        query[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(query as CFDictionary, &value) == errSecSuccess,
              let data = value as? Data else { return nil }
        return String(data:data, encoding:.utf8)
    }
    static func save(_ token:String,civit:Bool = false) throws {
        let key = key(civit)
        var code: OSStatus
        if token.isEmpty {
            code = SecItemDelete(key as CFDictionary)
            if code == errSecItemNotFound { return }
        } else {
            let attributes = [kSecValueData as String:Data(token.utf8)]
            code = SecItemUpdate(key as CFDictionary, attributes as CFDictionary)
            if code == errSecItemNotFound {
                code = SecItemAdd(key.merging(attributes) { $1 } as CFDictionary, nil)
            }
        }
        if code != errSecSuccess { throw NSError(domain:NSOSStatusErrorDomain,code:Int(code)) }
    }
}
