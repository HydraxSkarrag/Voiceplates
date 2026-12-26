import Foundation

/// English text is the key; translations are in Resources/<language>.lproj/Localizable.strings.
func tr(_ english: String) -> String { NSLocalizedString(english, comment: "") }

func tr(_ english: String, _ argument: CVarArg) -> String { String(format: tr(english), argument) }
