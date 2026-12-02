//
//  ClipboardContent.swift
//  StoneClipboarderTool
//
//  Created by Heorhii Savoiskyi on 15.02.2026. (moved date)
//

import Foundation

/// One capture from the pasteboard, handed from ClipboardManager to CBViewModel.
/// Text carries its formatting when Keep text formatting is on and the copy
/// had any; Passwords fingerprints ignore it.
enum ClipboardContent: Sendable {
    case text(String, RichText? = nil)
    case image(Data)                             // encoded image bytes (PNG, TIFF, …) as provided
    case file(URL, String, Data)                 // URL, UTI, Data
    case combined(String, Data, RichText? = nil) // Text + image bytes together
}

/// The app in front when something was copied.
struct CaptureSource: Equatable, Sendable {
    let bundleID: String
    let name: String
}
