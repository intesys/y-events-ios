import Foundation

/// Default keys for the values that accompany an event.
public enum EventKeys {
    /**
     Default key to log event's tags
     */
    public static let tagsKey: String = "yevents_event_tags"

    /**
     Default key to log event's type
     */
    public static let typeKey: String = "yevents_event_type"

    /**
     Default key to log library version
     */
    public static let versionKey: String = "yevents_version"
}
