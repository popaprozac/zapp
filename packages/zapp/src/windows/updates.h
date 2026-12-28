// What updates.zs calls: Windows' own downloads, hashes, signatures and
// decompressing, and what setup.h knows of this copy and does to it. Z reads
// the declarations on any system; on Windows its headers and setup.h have them.
#pragma once
#if defined(_WIN32)
#include "../shared/native.h"
#include <bcrypt.h>
#include <compressapi.h>
#include <winhttp.h>
#else
#include <stdint.h>
#include <wchar.h>
typedef int32_t BOOL, NTSTATUS;
typedef uint32_t DWORD, ULONG;
typedef uint16_t INTERNET_PORT;
typedef uint64_t ULONGLONG, SIZE_T;
typedef uintptr_t DWORD_PTR;
typedef uint8_t *PUCHAR;
typedef const wchar_t *LPCWSTR;
typedef void *HINTERNET, *BCRYPT_ALG_HANDLE, *BCRYPT_KEY_HANDLE;
typedef struct COMPRESSOR_HANDLE__ *COMPRESSOR_HANDLE;
typedef struct COMPRESS_ALLOCATION_ROUTINES COMPRESS_ALLOCATION_ROUTINES;

DWORD GetLastError(void);
DWORD GetCurrentProcessId(void);
ULONGLONG GetTickCount64(void);
BOOL CopyFileW(LPCWSTR lpExistingFileName, LPCWSTR lpNewFileName, BOOL bFailIfExists);

HINTERNET WinHttpOpen(LPCWSTR agent, DWORD access, LPCWSTR proxy, LPCWSTR bypass, DWORD flags);
HINTERNET WinHttpConnect(HINTERNET session, LPCWSTR server, INTERNET_PORT port, DWORD reserved);
HINTERNET WinHttpOpenRequest(HINTERNET connection, LPCWSTR verb, LPCWSTR object, LPCWSTR version, LPCWSTR referrer, LPCWSTR *types, DWORD flags);
BOOL WinHttpSendRequest(HINTERNET request, LPCWSTR headers, DWORD headersLength, void *body, DWORD bodyLength, DWORD total, DWORD_PTR context);
BOOL WinHttpReceiveResponse(HINTERNET request, void *reserved);
BOOL WinHttpReadData(HINTERNET request, void *buffer, DWORD size, DWORD *read);
BOOL WinHttpCloseHandle(HINTERNET handle);

NTSTATUS BCryptOpenAlgorithmProvider(BCRYPT_ALG_HANDLE *phAlgorithm, LPCWSTR pszAlgId, LPCWSTR pszImplementation, ULONG dwFlags);
NTSTATUS BCryptCloseAlgorithmProvider(BCRYPT_ALG_HANDLE hAlgorithm, ULONG dwFlags);
NTSTATUS BCryptHash(BCRYPT_ALG_HANDLE hAlgorithm, PUCHAR pbSecret, ULONG cbSecret, PUCHAR pbInput, ULONG cbInput, PUCHAR pbOutput, ULONG cbOutput);
NTSTATUS BCryptImportKeyPair(BCRYPT_ALG_HANDLE hAlgorithm, BCRYPT_KEY_HANDLE hImportKey, LPCWSTR pszBlobType, BCRYPT_KEY_HANDLE *phKey, PUCHAR pbInput, ULONG cbInput, ULONG dwFlags);
NTSTATUS BCryptVerifySignature(BCRYPT_KEY_HANDLE hKey, void *pPaddingInfo, PUCHAR pbHash, ULONG cbHash, PUCHAR pbSignature, ULONG cbSignature, ULONG dwFlags);
NTSTATUS BCryptDestroyKey(BCRYPT_KEY_HANDLE hKey);

BOOL CreateDecompressor(DWORD Algorithm, COMPRESS_ALLOCATION_ROUTINES *AllocationRoutines, COMPRESSOR_HANDLE *DecompressorHandle);
BOOL Decompress(COMPRESSOR_HANDLE DecompressorHandle, void *CompressedData, SIZE_T CompressedDataSize, void *UncompressedBuffer, SIZE_T UncompressedBufferSize, SIZE_T *UncompressedDataSize);
BOOL CloseDecompressor(COMPRESSOR_HANDLE DecompressorHandle);

const char *win_update_here(void);
DWORD win_http_status(HINTERNET request);
int32_t win_update_unpack(const char *setup, const char *folder);
int32_t win_update_install(const char *app, const char *version, const char *exe);
#endif
