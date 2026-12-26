import 'dart:ffi';
import 'dart:isolate';

import 'package:crypto/crypto.dart' show sha256;
import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:hazelnut_logic/device_key_service.dart';

/// Nicht exportierbarer P-256-Schlüssel des Windows-Benutzers über CNG: im TPM, ohne TPM im Software-Speicher von Windows.
class WindowsDeviceKeyStore implements DeviceKeyStore {
  const WindowsDeviceKeyStore([this._keyName = 'hazelnut_device_key']);

  final String _keyName;

  static Future<void> _last = Future.value();

  // Nacheinander, damit nie zwei Schlüssel entstehen; eigener Isolate, denn das TPM ist langsam
  static Future<T> _run<T>(T Function() work) {
    final result = _last.then((_) => Isolate.run(work));
    _last = result.then((_) {}, onError: (_) {});
    return result;
  }

  @override
  Future<DeviceSignature> sign(Uint8List message) {
    final name = _keyName;
    return _run(() => _sign(name, Uint8List.fromList(sha256.convert(message).bytes)));
  }

  @override
  Future<void> delete() {
    final name = _keyName;
    return _run(() => _delete(name));
  }
}

const _providers = ['Microsoft Platform Crypto Provider', 'Microsoft Software Key Storage Provider'];

// NTE_BAD_KEYSET und NTE_NOT_FOUND: Den Schlüssel gibt es nicht. Alles andere ist ein Fehler.
const _missing = {0x80090016, 0x80090011};

final _ncrypt = DynamicLibrary.open('ncrypt.dll');
final _openProvider = _ncrypt.lookupFunction<Int32 Function(Pointer<IntPtr>, Pointer<Utf16>, Uint32),
    int Function(Pointer<IntPtr>, Pointer<Utf16>, int)>('NCryptOpenStorageProvider');
final _openKey = _ncrypt.lookupFunction<Int32 Function(IntPtr, Pointer<IntPtr>, Pointer<Utf16>, Uint32, Uint32),
    int Function(int, Pointer<IntPtr>, Pointer<Utf16>, int, int)>('NCryptOpenKey');
final _createKey = _ncrypt.lookupFunction<
    Int32 Function(IntPtr, Pointer<IntPtr>, Pointer<Utf16>, Pointer<Utf16>, Uint32, Uint32),
    int Function(int, Pointer<IntPtr>, Pointer<Utf16>, Pointer<Utf16>, int, int)>('NCryptCreatePersistedKey');
final _setProperty = _ncrypt.lookupFunction<Int32 Function(IntPtr, Pointer<Utf16>, Pointer<Uint8>, Uint32, Uint32),
    int Function(int, Pointer<Utf16>, Pointer<Uint8>, int, int)>('NCryptSetProperty');
final _finalizeKey = _ncrypt.lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('NCryptFinalizeKey');
final _exportKey = _ncrypt.lookupFunction<
    Int32 Function(IntPtr, IntPtr, Pointer<Utf16>, Pointer<Void>, Pointer<Uint8>, Uint32, Pointer<Uint32>, Uint32),
    int Function(int, int, Pointer<Utf16>, Pointer<Void>, Pointer<Uint8>, int, Pointer<Uint32>, int)>('NCryptExportKey');
final _signHash = _ncrypt.lookupFunction<
    Int32 Function(IntPtr, Pointer<Void>, Pointer<Uint8>, Uint32, Pointer<Uint8>, Uint32, Pointer<Uint32>, Uint32),
    int Function(int, Pointer<Void>, Pointer<Uint8>, int, Pointer<Uint8>, int, Pointer<Uint32>, int)>('NCryptSignHash');
final _deleteKey = _ncrypt.lookupFunction<Int32 Function(IntPtr, Uint32), int Function(int, int)>('NCryptDeleteKey');
final _freeObject = _ncrypt.lookupFunction<Int32 Function(IntPtr), int Function(int)>('NCryptFreeObject');

class CngException implements Exception {
  CngException(this.function, int status) : status = status.toUnsigned(32);

  final String function;
  final int status;

  @override
  String toString() => '$function: 0x${status.toRadixString(16)}';
}

void _check(int status, String function) {
  if (status != 0) throw CngException(function, status);
}

T _withProvider<T>(String provider, T Function(int handle, Arena arena) work) => using((arena) {
  final handle = arena<IntPtr>();
  _check(_openProvider(handle, provider.toNativeUtf16(allocator: arena), 0), 'NCryptOpenStorageProvider');
  try {
    return work(handle.value, arena);
  } finally {
    _freeObject(handle.value);
  }
});

/// Ruft [work] mit dem vorhandenen Schlüssel auf, null ohne Schlüssel.
T? _withKey<T>(String provider, String name, T Function(int key, Arena arena) work) =>
    _withProvider(provider, (handle, arena) {
      final key = arena<IntPtr>();
      final status = _openKey(handle, key, name.toNativeUtf16(allocator: arena), 0, 0);
      if (_missing.contains(status.toUnsigned(32))) return null;
      _check(status, 'NCryptOpenKey');
      try {
        return work(key.value, arena);
      } finally {
        _freeObject(key.value);
      }
    });

void _create(String provider, String name) => _withProvider(provider, (handle, arena) {
  final key = arena<IntPtr>();
  _check(_createKey(handle, key, 'ECDSA_P256'.toNativeUtf16(allocator: arena), name.toNativeUtf16(allocator: arena), 0, 0),
      'NCryptCreatePersistedKey');
  try {
    // 0 = der private Teil lässt sich nie exportieren
    _check(_setProperty(key.value, 'Export Policy'.toNativeUtf16(allocator: arena), arena<Uint32>().cast(), 4, 0),
        'NCryptSetProperty');
    _check(_finalizeKey(key.value, 0), 'NCryptFinalizeKey');
  } finally {
    _freeObject(key.value);
  }
});

DeviceSignature _sign(String name, Uint8List hash) {
  DeviceSignature? existing(String provider) => _withKey(provider, name, (key, arena) => _signWith(key, hash, arena));

  // Ein PC ohne nutzbares TPM meldet je nach Gerät andere Fehler, deshalb zählt dort jeder als „kein TPM“.
  // Kommt das TPM zurück, gilt wieder sein Schlüssel, weil es zuerst gefragt wird.
  try {
    final signature = existing(_providers[0]);
    if (signature != null) return signature;
  } on CngException catch (e) {
    debugPrint('[Geräteschlüssel] TPM nicht nutzbar: $e');
  }
  final signature = existing(_providers[1]);
  if (signature != null) return signature;

  try {
    _create(_providers[0], name);
    return existing(_providers[0])!;
  } on CngException catch (e) {
    debugPrint('[Geräteschlüssel] Nicht im TPM angelegt: $e');
  }
  _create(_providers[1], name);
  return existing(_providers[1])!;
}

DeviceSignature _signWith(int key, Uint8List hash, Arena arena) {
  final length = arena<Uint32>();

  // BCRYPT_ECCKEY_BLOB: 4 Byte Kennung, 4 Byte Länge, dann X und Y
  final blob = arena<Uint8>(72);
  _check(_exportKey(key, 0, 'ECCPUBLICBLOB'.toNativeUtf16(allocator: arena), nullptr, blob, 72, length, 0), 'NCryptExportKey');
  final point = Uint8List.fromList(blob.asTypedList(length.value).sublist(8));

  final input = arena<Uint8>(hash.length)..asTypedList(hash.length).setAll(0, hash);
  final output = arena<Uint8>(64);
  _check(_signHash(key, nullptr, input, hash.length, output, 64, length, 0), 'NCryptSignHash');
  final signature = Uint8List.fromList(output.asTypedList(length.value));

  return (publicKey: p256PublicKeyToDer(point), signature: ecdsaSignatureToDer(signature));
}

void _delete(String name) {
  for (final provider in _providers) {
    try {
      _withProvider(provider, (handle, arena) {
        final key = arena<IntPtr>();
        final status = _openKey(handle, key, name.toNativeUtf16(allocator: arena), 0, 0);
        if (_missing.contains(status.toUnsigned(32))) return;
        _check(status, 'NCryptOpenKey');
        final deleted = _deleteKey(key.value, 0); // gibt den Handle nur bei Erfolg selbst frei
        if (deleted != 0) _freeObject(key.value);
        _check(deleted, 'NCryptDeleteKey');
      });
    } on CngException catch (e) {
      if (provider == _providers[1]) rethrow;
      debugPrint('[Geräteschlüssel] Im TPM nicht gelöscht: $e');
    }
  }
}

/// Öffentlicher P-256-Schlüssel (X||Y, 64 Byte) als SPKI-DER, wie Android ihn liefert.
@visibleForTesting
Uint8List p256PublicKeyToDer(Uint8List xy) {
  if (xy.length != 64) throw ArgumentError.value(xy.length, 'xy', 'erwartet 64 Byte');
  return Uint8List.fromList([
    0x30, 0x59, 0x30, 0x13, 0x06, 0x07, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x02, 0x01, // ecPublicKey
    0x06, 0x08, 0x2a, 0x86, 0x48, 0xce, 0x3d, 0x03, 0x01, 0x07, // prime256v1
    0x03, 0x42, 0x00, 0x04, ...xy,
  ]);
}

/// ECDSA-Signatur r||s (64 Byte) als DER.
@visibleForTesting
Uint8List ecdsaSignatureToDer(Uint8List rs) {
  if (rs.length != 64) throw ArgumentError.value(rs.length, 'rs', 'erwartet 64 Byte');
  List<int> integer(Uint8List bytes) {
    final start = bytes.indexWhere((b) => b != 0);
    final digits = start < 0 ? [0] : bytes.sublist(start);
    // DER-Zahlen haben ein Vorzeichen: hohes Bit braucht eine führende Null
    final value = [if (digits.first >= 0x80) 0, ...digits];
    return [0x02, value.length, ...value];
  }

  final body = [...integer(rs.sublist(0, 32)), ...integer(rs.sublist(32))];
  return Uint8List.fromList([0x30, body.length, ...body]);
}
