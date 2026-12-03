import Testing

extension Trait where Self == TimeLimitTrait {
    /// The limit of a test that would wait for good when what it waits for never comes. It counts the test's wait for
    /// the main thread too, which every hosted test shares, so it is far above what the whole suite takes on a slow
    /// Mac. A test past its limit also costs the run every test still going: xcodebuild stops the app and starts it
    /// again. The Checks workflow reads the number: it warns once the suite takes half of it.
    static var untilItIsAHang: Self { .timeLimit(.minutes(30)) }
}
