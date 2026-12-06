import Foundation

/// A translated string from the app's .lproj folders. "%@" and "%lld" in the
/// key are filled in from the arguments, in order.
func L(_ key: String, _ args: CVarArg...) -> String {
    let format = NSLocalizedString(key, comment: "")
    return args.isEmpty ? format : String(format: format, locale: Locale.current, arguments: args)
}
