// What folders.zs calls. Z reads the declarations on any system.
#pragma once
#if defined(_WIN32)
#include "../shared/native.h"
#else
#include "webview2.h"
typedef GUID KNOWNFOLDERID;
extern const KNOWNFOLDERID FOLDERID_Profile, FOLDERID_Desktop, FOLDERID_Documents, FOLDERID_Downloads;
HRESULT SHGetKnownFolderPath(const KNOWNFOLDERID *const rfid, DWORD dwFlags, void *hToken, LPWSTR *ppszPath);
#endif
