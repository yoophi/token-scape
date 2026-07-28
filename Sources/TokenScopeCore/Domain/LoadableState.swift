import Foundation

public enum LoadableState<Value: Sendable>: Sendable {
    case idle
    case loaded(Value, at: Date)
    case stale(Value, error: String, at: Date)
    case failed(error: String, at: Date)

    public var value: Value? {
        switch self {
        case .idle, .failed:
            return nil
        case .loaded(let value, _), .stale(let value, _, _):
            return value
        }
    }

    public var errorMessage: String? {
        switch self {
        case .idle, .loaded:
            return nil
        case .stale(_, let error, _), .failed(let error, _):
            return error
        }
    }

    public var loadedAt: Date? {
        switch self {
        case .idle:
            return nil
        case .loaded(_, let date), .stale(_, _, let date), .failed(_, let date):
            return date
        }
    }

    public func applying(_ source: UsageSource<Value>, at date: Date) -> LoadableState<Value> {
        switch source {
        case .loaded(let value):
            return .loaded(value, at: date)
        case .failed(let error):
            if let currentValue = value {
                return .stale(currentValue, error: error, at: date)
            }
            return .failed(error: error, at: date)
        }
    }
}
