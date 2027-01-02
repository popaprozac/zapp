// zapp/private on Windows and Linux, where what it allows on a Mac is public.
// An app calls it on every platform.

// A WebViewRef's openDevTools() opens them without it.
@thread(main)
export function allowPageDevTools(): void {}

// A WebView's `muted` silences its page without it.
@thread(main)
export function allowPageMuting(): void {}

// Pages are see-through where a WebView's `background` says so, without it.
@thread(main)
export function allowSeeThroughPages(): void {}
