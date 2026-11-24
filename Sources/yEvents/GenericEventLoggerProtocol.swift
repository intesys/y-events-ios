import Foundation

/**
 Generic Protocol usable by the client to group different "logging services"

 example:
 ```
 extension GenericEventLoggerProtocol where Self: KibanaEventProtocol & FirebaseEventProtocol {
     func log() {
         self.logWithKibana()
         self.logWithFirebase()
     }
 }
 ```
 */
public protocol GenericEventLoggerProtocol {

    /**
     Starts the log action
     */
    func log()
}
