// Native creation establishes the family ceiling. A related window chooses
// reception independently; disabling it does not revoke descendant authority.
internal readonly struct WindowFileDropPolicy {
  familyAllowed: boolean = false;
  enabled: boolean = false;

  function related(enabled: boolean): Option<WindowFileDropPolicy> {
    if (enabled && !this.familyAllowed) return Option.none;
    return Option.some(WindowFileDropPolicy({ familyAllowed: this.familyAllowed, enabled }));
  }
}

internal function nativeWindowFileDropPolicy(enabled: boolean): WindowFileDropPolicy {
  return WindowFileDropPolicy({ familyAllowed: enabled, enabled });
}
