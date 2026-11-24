import Foundation

extension URLResponse {
    var responseStatusCode: Int? {
        (self as? HTTPURLResponse)?.statusCode
    }

    var isSuccessful: Bool {
        guard let statusCode = self.responseStatusCode else {
            return false
        }
        return (200..<300).contains(statusCode)
    }
}
