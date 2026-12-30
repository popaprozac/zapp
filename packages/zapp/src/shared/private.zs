// zapp/private on Windows and Linux, where what it allows on a Mac is public.
// An app calls it on every platform.

// Pages are see-through where a WebView's `background` says so, without it.
@thread(main)
export function allowSeeThroughPages(): void {}
