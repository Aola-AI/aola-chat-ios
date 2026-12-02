# AolaChat guide

The details behind the [README](../README.md): everything about showing the chat, card taps, options, privacy and testing.

## Requirements

- iOS 15 or later, Swift 5.9 or later, Xcode 16 or later (also for the Example).
- The package adds no tracking or analytics. What a visitor types in the chat goes to your business's chat, as on your website.
- Only chat pages (`https://chat.aola.ai/c/<slug>`) load inside the chat. Links open outside it: `https`, `mailto` and `tel` links in the browser, Mail or Phone, and links to another business's chat page in the browser. Links with any other scheme are dropped.

## Install

In Xcode: **File → Add Package Dependencies…**, enter

```
https://github.com/Aola-AI/aola-chat-ios
```

and choose **Up to Next Major Version** from `1.1.0`. This is the only official source of the package.

Or in `Package.swift`:

```swift
.package(url: "https://github.com/Aola-AI/aola-chat-ios", from: "1.1.0")
```

## Before you start

You need your chat's **slug**: the last part of your chat's own page link, shown in Aola under **Web chat → Install**. For a link like `https://chat.aola.ai/c/my-shop`, the slug is `my-shop`.

Your chat's own page must be switched on in Aola. If it is off, the app shows nothing to chat with.

## Show the chat

In the examples, replace `my-shop` with your chat's slug.

SwiftUI:

```swift
import SwiftUI
import AolaChat

struct HomeView: View {
    @State private var showChat = false

    var body: some View {
        Button("Chat with us") { showChat = true }
            .sheet(isPresented: $showChat) {
                AolaChatView(slug: "my-shop")
            }
    }
}
```

UIKit:

```swift
import UIKit
import AolaChat

let chat = AolaChatViewController(slug: "my-shop")
present(chat, animated: true)
// or push it: navigationController?.pushViewController(chat, animated: true)
```

The visitor closes the chat the way your app shows it: a sheet (SwiftUI's `.sheet`, UIKit's default `present`) closes with a swipe down, and a pushed chat with the back button. A full-screen presentation has no way out of its own: give it your own close button.

A runnable version is in [`Example/`](../Example).

The package loads `https://chat.aola.ai/c/<slug>` and adds three parameters: `app=1` (tells the page it runs inside an app), `ref` (see below) and `lang` (the first two letters of the phone's preferred language, if any). The conversation is kept in the web view's storage on the device, so it is still there when the visitor closes the chat and opens it again.

If the `slug` you give `AolaChatView` changes while it is on screen, the chat reloads for the new slug (the old chat is hidden meanwhile).

An invalid slug (letters, digits and dashes only, 3 to 40 characters) loads nothing and logs one line with `os_log`; it never crashes.

## Card taps

When a visitor taps an event or product card, the package tells your app. Open your own screen for it and return `true`. Return `false` (or set no handler) and the card's link opens in the browser.

```swift
AolaChatView(slug: "my-shop") { card in
    // card.url: the item's page on your website; card.kind: .event or .product
    guard card.url.host == "www.my-shop.example" else { return false }
    router.open(path: card.url.path, kind: card.kind)
    return true
}
```

UIKit:

```swift
chat.onCardTap = { card in
    guard card.url.host == "www.my-shop.example" else { return false }
    router.open(path: card.url.path, kind: card.kind)
    return true
}
```

Route by `card.url`, the item's page on your website: map it to your own screen the way your app already handles links to your website. It may carry extra query parameters (tracking ones, for example). `card.itemId` is Aola's short id for the item, useful in your logs; it is not your catalog's id.

The handler runs on the main actor. It runs only while the chat is on screen (in an active window, with no sheet or other screen presented over it), and at most once a second: the page can send card messages without a tap, so extra ones are dropped. The same limit applies to links that open outside the chat. Treat `card.url` as untrusted: check `card.url.host` before you open one of your own screens with it.

### The card message

The chat page, opened with `app=1`, tells the package about a tap with a message of exactly four keys:

- `type`: `"aola:open"`;
- `url`: an absolute `https` address with a host;
- `item_id`: 1 to 64 characters from `a-z`, `0-9`, `_` and `-`;
- `kind`: `"event"` or `"product"`.

The whole message is at most 4 KB as JSON. The package ignores any other message: a missing or extra key, another kind, a value of the wrong type. This contract is fixed for `app=1`.

## Signed-in customers

If your app has its own sign-in, the chat can open as that customer. The bot then knows the details your token carries (name, phone, email), and never asks for them.

Upgrading from 1.0.0: if your code writes the module name before a type (`AolaChat.AolaChatView`), drop the `AolaChat.` prefix; `AolaChat` is now the sign-out type.

1. In Aola: **Web chat → Install → Signed-in customers → Create secret** (org owners and admins). The secret stays on your server, never in the app.
2. Your server signs a token for the customer. Node sample:

```js
import jwt from 'jsonwebtoken';

const token = jwt.sign(
  { sub, name, email, phone },
  process.env.AOLA_SECRET,
  { algorithm: 'HS256', expiresIn: '1h' }
);
```

   The claims:

   - `sub` is required, 1 to 128 characters. It is your id for the customer.
   - `exp` is required, at most 24 hours ahead. Use 1 hour.
   - `name` is at most 100 characters, `email` at most 254, `phone` at most 32. A claim that breaks its limit is dropped.
   - The whole token is at most 4096 bytes.
   - Only HS256 is accepted.
   - The key is the whole secret string, as UTF-8 bytes.

3. The app fetches a fresh token every time it opens the chat, because tokens are short-lived. Then it passes the token to the chat.

SwiftUI:

```swift
struct HomeView: View {
    @State private var userToken: String?
    @State private var showChat = false

    var body: some View {
        Button("Chat with us") {
            Task {
                // Ask your server for a fresh token for the signed-in customer.
                userToken = try? await api.fetchChatToken()
                showChat = true
            }
        }
        .sheet(isPresented: $showChat) {
            AolaChatView(slug: "my-shop", userToken: userToken)
        }
    }
}
```

UIKit:

```swift
let token = try await api.fetchChatToken()
let chat = AolaChatViewController(slug: "my-shop", userToken: token)
present(chat, animated: true)
```

4. When the customer signs out of your app, stop passing the token (`nil`), then call:

```swift
await AolaChat.signOut()
```

`signOut()` runs on the main actor. From sync code, use `Task { await AolaChat.signOut() }`. It drops any open chat's page, removes the website data of aola.ai sites (chat.aola.ai included, because WebKit groups the record by aola.ai) from the app's web storage, and reloads open chats as guests. The data of other websites in your app's web views is kept. No chat starts loading until the removal has finished.

`signOut()` only drops the chats this package shows. If your app also shows the Aola chat or website widget in its own web views, close those before you sign out.

Details:

- The token travels after `#` in the address (`#id=<token>`). The part after `#` is never sent to a server. The package never logs the token.
- If the `userToken` you give `AolaChatView` changes while it is on screen, the chat reloads. With UIKit, the token is set when you create the controller: present a new `AolaChatViewController`.
- A token that is not JWT-shaped (three base64url parts) or is over 4096 bytes is ignored. The chat opens without sign-in (the device's existing chat, if any), and the package logs one `os_log` line without the token.
- If Aola refuses a token (expired, wrong secret, sign-in turned off), the chat stays as it was.
- A signed-in session lasts 24 hours on Aola's side. Each open with a fresh token renews it.
- Never put the token or user data in `ref`, and never log the token yourself.

## Options

`ref` is a short label saying where in your app the chat was opened. It defaults to `ios`. Use 1 to 40 characters from `a-z`, `0-9`, `_` and `-`. It is sent in the page address and kept with the conversation, so never put personal data in it: no user ids, names, email addresses or phone numbers.

```swift
AolaChatView(slug: "my-shop", ref: "order-help")
```

## What the package does and does not do

- It shows one chat page in a web view and passes card taps to your app.
- Only chat pages (`https://chat.aola.ai/c/<slug>`) load in the web view, in any frame, and never in a new window. Links in the chat open outside it, and only `https`, `mailto` and `tel` links are allowed; everything else is dropped. A link to another business's chat page opens in the browser.
- It never opens a new window, and shows one chat web view at a time.
- It adds no tracking or analytics. What a visitor types in the chat goes to your business's chat, as on your website. It ships a privacy manifest (`PrivacyInfo.xcprivacy`); see [App Privacy details](#app-privacy-details).
- The package itself makes no network requests; the web view only loads chat pages on `https://chat.aola.ai`.

## App Privacy details

The package adds no tracking or analytics. The chat may ask the visitor for a name, a phone number or an email address, and sends what they type to your business's chat, as on your website. When your app passes a `userToken`, the customer's name, email address, phone number and user id (`sub`) are sent to your business's chat too. In your app's App Store privacy details, list these data types as linked to the user, not used for tracking, and collected for app functionality:

- Name
- Email Address
- Phone Number
- User ID
- Other User Content

The package's privacy manifest (`PrivacyInfo.xcprivacy`) declares the same.

## Security

- Only chat pages (`https://chat.aola.ai/c/<slug>`) load in the web view. Other links open outside (https, mailto and tel only), and so do links to another business's chat page.
- Card links are untrusted: check `card.url.host` before you open your own screen.
- The page can't use the camera, the microphone or the motion sensors: the package turns those requests down. WebKit has no switch for location, so there is nothing to turn down there; the chat page never asks for location.
- Link previews (long press on a link) are off, so no page outside the chat is loaded in a preview.
- The package adds no tracking or analytics and ships a privacy manifest.
- Report vulnerabilities privately, see [SECURITY.md](../SECURITY.md).
- `https://github.com/Aola-AI/aola-chat-ios` is the only official source of this package.

## Test on a real iPhone

Web views behave differently on simulators and real phones, especially with links that try to open a new window. Before you ship, on a real iPhone:

- [ ] Open the chat in your app and ask the bot for an event or a product.
- [ ] Tap a card. Your own screen opens, or the browser opens if the link is not one of yours.
- [ ] Tap a link in a bot reply, and "Powered by Aola". Each opens outside the chat, and the chat stays where it was.
- [ ] Tap a `mailto:` or `tel:` link, if the bot shows one. Mail or Phone opens.
- [ ] Close the chat screen and open it again. The conversation is still there.
- [ ] On a phone with no mail app, tap a `mailto:` link. The app does not crash.
- [ ] Open the chat signed in: the bot never asks for the name, phone or email your token carries.
- [ ] Sign out, then open the chat: it is empty.
- [ ] Turn the network off, open the chat: a retry button shows. Turn it on and tap retry: the chat appears.

## Live test (for contributors)

The unit tests run offline. One extra test talks to a real chat page and is skipped unless you give it a slug. Pass it with the `TEST_RUNNER_` prefix so it reaches the simulator:

```sh
TEST_RUNNER_AOLA_TEST_SLUG=<slug> xcodebuild test -scheme AolaChat \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  -only-testing:AolaChatTests/LiveBridgeTests
```

The full suite with strict flags, as CI runs it:

```sh
xcodebuild test -scheme AolaChat \
  -destination 'platform=iOS Simulator,name=iPhone 17' \
  OTHER_SWIFT_FLAGS='-strict-concurrency=complete -warnings-as-errors'
```

## License

MIT, see [LICENSE](../LICENSE).
