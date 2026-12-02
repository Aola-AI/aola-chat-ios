# AolaChat for iOS

Show your business's Aola chat inside your iOS app, in one line.

## Requirements

iOS 15 or later, Xcode 16 or later.

## Install

In Xcode: **File → Add Package Dependencies…**, enter `https://github.com/Aola-AI/aola-chat-ios`, and choose **Up to Next Major Version** from `1.1.0`.

Or in `Package.swift`:

```swift
.package(url: "https://github.com/Aola-AI/aola-chat-ios", from: "1.1.0")
```

This is the only official source of the package.

## Show the chat

Replace `my-shop` with your chat's slug (the last part of your chat page link, like `https://chat.aola.ai/c/my-shop`).

SwiftUI:

```swift
AolaChatView(slug: "my-shop")
```

UIKit:

```swift
let chat = AolaChatViewController(slug: "my-shop")
present(chat, animated: true)
```

## Card taps

When a visitor taps an event or product card, you can open your own screen. Return `true` if you did; return `false` and the link opens in the browser.

```swift
AolaChatView(slug: "my-shop") { card in
    guard card.url.host == "www.my-shop.example" else { return false }
    router.open(path: card.url.path, kind: card.kind)
    return true
}
```

`card.itemId` is Aola's id for the item, handy in your logs.

## Signed-in customers

Your server signs a token for the customer. The chat then knows who they are and never asks for the details your token carries.

```swift
AolaChatView(slug: "my-shop", userToken: token)
```

To sign out, stop passing the token, then:

```swift
await AolaChat.signOut()
```

Steps and details are in the [guide](docs/GUIDE.md#signed-in-customers).

## Privacy

The package adds no tracking or analytics. What the visitor types goes to your business's chat, as on your website. A signed-in customer's name, email, phone and user id go there too. See the guide for App Store privacy details.

## Security

- Only chat pages load inside the chat.
- Links to the outside open in the browser, Mail or Phone: only https, mailto and tel, only while the chat is on screen, at most once a second.
- Camera, microphone and motion requests are denied.

Report vulnerabilities privately, see [SECURITY.md](SECURITY.md).

## More

[docs/GUIDE.md](docs/GUIDE.md): options, the card message, App Privacy details, closing the chat, a real-iPhone checklist.

## License

MIT, see [LICENSE](LICENSE).
