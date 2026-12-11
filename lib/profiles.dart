import 'dart:convert';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:yaml/yaml.dart';

const _maxProfileBytes = 8 * 1024 * 1024;

class ClashProfile {
  const ClashProfile._(this.name, this.source, this.relays);

  factory ClashProfile.parse(String name, String source) {
    final Object? document;
    try {
      document = loadYaml(source);
    } catch (_) {
      throw const FormatException('The file is not valid Clash YAML.');
    }
    if (document is! Map) {
      throw const FormatException('Choose a Clash YAML configuration.');
    }
    final nodes = document['proxies'];
    final groups = document['proxy-groups'];
    final relayNames = <String>{};
    for (final section in [nodes, groups]) {
      if (section is! List) continue;
      for (final entry in section.whereType<Map>()) {
        final name = entry['name'];
        if (name is String && name.trim().isNotEmpty) relayNames.add(name);
      }
    }
    if (relayNames.isEmpty) {
      throw const FormatException('No proxies or proxy groups were found.');
    }
    final String relayConfig;
    try {
      relayConfig = jsonEncode({
        'proxies': nodes,
        'proxy-groups': groups,
        'proxy-providers': document['proxy-providers'],
      });
    } catch (_) {
      throw const FormatException(
        'The Clash relay definitions contain unsupported YAML values.',
      );
    }
    return ClashProfile._(name, relayConfig, List.unmodifiable(relayNames));
  }

  final String name;
  final String source;
  final List<String> relays;

  static Future<ClashProfile?> pickFile() async {
    final file = await openFile();
    if (file == null) return null;
    if (await file.length() > _maxProfileBytes) {
      throw const FormatException('Choose a configuration smaller than 8 MB.');
    }
    final name = file.name.replaceFirst(
      RegExp(r'\.(ya?ml|bin)$', caseSensitive: false),
      '',
    );
    return ClashProfile.parse(
      name.isEmpty ? file.name : name,
      utf8.decode(await file.readAsBytes()),
    );
  }

  static Future<ClashProfile> fromQr(String value) async {
    final code = Uri.tryParse(value.trim());
    if (code != null &&
        {'http', 'https', 'clash', 'clashmeta'}.contains(code.scheme)) {
      return fromUrl(value);
    }
    return ClashProfile.parse('QR configuration', value);
  }

  static Future<ClashProfile> fromUrl(String value) async {
    var url = Uri.tryParse(value.trim());
    if (url != null &&
        {'clash', 'clashmeta'}.contains(url.scheme) &&
        url.host == 'install-config') {
      url = Uri.tryParse(url.queryParameters['url'] ?? '');
    }
    if (url == null ||
        !{'http', 'https'}.contains(url.scheme) ||
        url.host.isEmpty ||
        url.userInfo.isNotEmpty) {
      throw const FormatException(
        'Enter an HTTP or HTTPS Clash subscription URL.',
      );
    }
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 15);
    try {
      final request = await client.getUrl(url);
      request.headers.set(HttpHeaders.userAgentHeader, 'mihomo');
      final response = await request.close().timeout(
        const Duration(seconds: 20),
      );
      if (response.statusCode != HttpStatus.ok) {
        throw FormatException(
          'The subscription server returned HTTP ${response.statusCode}.',
        );
      }
      final bytes = <int>[];
      await for (final chunk in response.timeout(const Duration(seconds: 20))) {
        if (bytes.length + chunk.length > _maxProfileBytes) {
          throw const FormatException(
            'Choose a configuration smaller than 8 MB.',
          );
        }
        bytes.addAll(chunk);
      }
      return ClashProfile.parse(url.host, utf8.decode(bytes));
    } on SocketException {
      throw const FormatException('Could not reach the subscription server.');
    } finally {
      client.close(force: true);
    }
  }

  Map<String, String> toJson() => {'name': name, 'source': source};
}

class SavedClashProfile {
  const SavedClashProfile(this.id, this.profile, this.relay);

  factory SavedClashProfile.fromJson(Map<String, dynamic> data) {
    final profile = ClashProfile.parse(
      data['name'] as String,
      data['source'] as String,
    );
    final relay = data['relay'] as String?;
    return SavedClashProfile(
      data['id'] as String? ?? 'original',
      profile,
      profile.relays.contains(relay) ? relay : null,
    );
  }

  final String id;
  final ClashProfile profile;
  final String? relay;

  Map<String, Object?> toJson() => {
    'id': id,
    ...profile.toJson(),
    'relay': relay,
  };
}

class ProfileLibrary {
  const ProfileLibrary([this.profiles = const [], this.selectedId]);

  final List<SavedClashProfile> profiles;
  final String? selectedId;

  SavedClashProfile? get selected =>
      profiles.where((entry) => entry.id == selectedId).firstOrNull;

  factory ProfileLibrary.fromJson(Map<String, dynamic> data) {
    final items = data['profiles'];
    if (items == null) {
      final original = SavedClashProfile.fromJson(data);
      return ProfileLibrary([original], original.id);
    }
    final profiles = (items as List)
        .map((item) => SavedClashProfile.fromJson(item as Map<String, dynamic>))
        .toList(growable: false);
    final id = data['selected'] as String?;
    return ProfileLibrary(
      profiles,
      profiles.any((profile) => profile.id == id)
          ? id
          : profiles.firstOrNull?.id,
    );
  }

  ProfileLibrary add(ClashProfile profile) {
    final duplicate = profiles
        .where(
          (entry) =>
              entry.profile.name == profile.name &&
              entry.profile.source == profile.source,
        )
        .firstOrNull;
    if (duplicate != null) return select(duplicate.id);
    final saved = SavedClashProfile(
      DateTime.now().microsecondsSinceEpoch.toString(),
      profile,
      profile.relays.length == 1 ? profile.relays.single : null,
    );
    return ProfileLibrary([...profiles, saved], saved.id);
  }

  ProfileLibrary select(String id) => ProfileLibrary(profiles, id);

  ProfileLibrary selectRelay(String relay) => ProfileLibrary([
    for (final entry in profiles)
      if (entry.id == selectedId)
        SavedClashProfile(entry.id, entry.profile, relay)
      else
        entry,
  ], selectedId);

  ProfileLibrary remove(String id) {
    final remaining = profiles.where((entry) => entry.id != id).toList();
    return ProfileLibrary(
      remaining,
      selectedId == id ? remaining.firstOrNull?.id : selectedId,
    );
  }

  Map<String, Object?> toJson() => {
    'selected': selectedId,
    'profiles': profiles.map((entry) => entry.toJson()).toList(),
  };
}

class ProfileStore {
  Future<File> _file() async {
    const platform = MethodChannel('cc.wuersan008.dualwarp/vpn');
    final directory = await platform.invokeMethod<String>('profileDirectory');
    if (directory == null) {
      throw StateError('The profile directory is unavailable.');
    }
    return File('$directory/clash.json');
  }

  Future<ProfileLibrary> load() async {
    final file = await _file();
    if (!await file.exists()) return const ProfileLibrary();
    return ProfileLibrary.fromJson(
      jsonDecode(await file.readAsString()) as Map<String, dynamic>,
    );
  }

  Future<void> save(ProfileLibrary library) async {
    final file = await _file();
    final pending = File('${file.path}.tmp');
    await pending.writeAsString(jsonEncode(library.toJson()), flush: true);
    await pending.rename(file.path);
  }
}
