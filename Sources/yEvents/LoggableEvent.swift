/**
 Protocol defines the interface for an object that will be encoded and used as body for an event request
 */
public protocol EventLogRequestBodyProtocol: AnyObject, Encodable {
    init?(event: LoggableEventProtocol)
}

/**
 Protocol that defines the interface for a standard loggable event
 */
public protocol LoggableEventProtocol {
    
    /**
     the event name
     */
    var name: String { get }

    /**
     List of additionalInfo to add to the analytics tracking
     */
    var additionalInfo: [String: Any]? { get }

    /**
     A list of properties to log
     */
    var properties: [String: String] { get }

    /**
     The type of `EventLogRequestBodyProtocol` to use to log this event
     */
    var logRequest: Encodable? { get }

    /**
     A list of tags associated with the event
     */
    var tags: [String] { get }

    /**
     The event's type
     */
    var type: String { get }
}
