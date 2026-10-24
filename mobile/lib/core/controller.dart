import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:path_provider/path_provider.dart';
import 'package:uuid/uuid.dart';

import 'api.dart';
import 'command.dart';
import 'store.dart';
import 'nas.dart';
import 'nas_store.dart';
import 'nas_backup.dart';
import 'nas_backup_service.dart';
import 'nas_recovery.dart';
import 'sync_engine.dart';

class SecureVault implements TokenVault {
  final FlutterSecureStorage storage = const FlutterSecureStorage(
    iOptions: IOSOptions(
      accessibility: KeychainAccessibility.unlocked_this_device,
    ),
  );
  @override
  Future<Json?> readSession() async {
    final value = await storage.read(key: 'session');
    return value == null ? null : jsonDecode(value) as Json;
  }

  @override
  Future<void> writeSession(Json? value) => value == null
      ? storage.delete(key: 'session')
      : storage.write(key: 'session', value: jsonEncode(value));
  Future<String> databaseKey(String identity) async {
    final key = 'database-key:$identity';
    final previous = await storage.read(key: key);
    if (previous != null) return previous;
    final random = Random.secure();
    final value = List.generate(
      32,
      (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
    ).join();
    await storage.write(key: key, value: value);
    return value;
  }
}

typedef StoreOpener = Future<OfflineStore> Function(Identity identity);

class AppController extends ChangeNotifier {
  AppController(
    this.vault, {
    this.storeOpener,
    this.localOnly = false,
    this.workspaceRepository,
  });
  final TokenVault vault;
  final StoreOpener? storeOpener;
  final bool localOnly;
  Api? api;
  OfflineStore? store;
  SyncEngine? engine;
  NasStore? nas;
  NasWorkspaceRepository? workspaceRepository;
  NasBackupService? backups;
  NasRestoreCandidate? _restoreCandidate;
  String localSlot = 'primary';
  String? backupWarning;
  bool hasPreviousWorkspace = false;
  List<Json> nasJournal = [], nasPolicies = [];
  List<Json> nasHistory = [];
  String? nasLockedThrough;
  List<Json> companies = [], queue = [];
  Map<String, List<Json>> cache = {};
  String locale = 'uz', status = '', deviceId = '', scopeHash = '';
  bool busy = false, syncing = false, online = false;
  Timer? _timer;
  bool _disposed = false;
  Future<void>? _syncFuture;

  String tr(String uz, String ru) => locale == 'uz' ? uz : ru;
  void toggleLocale() {
    locale = locale == 'uz' ? 'ru' : 'uz';
    notifyListeners();
  }

  bool get signedIn =>
      (localOnly && store != null) ||
      api?.session?['access_token'] != null ||
      api?.session?['refresh_token'] != null;
  Json? get company => rows('company').firstOrNull;
  Set<String> get permissions =>
      (company?['permissions'] as List? ?? []).cast<String>().toSet();
  List<Json> rows(String resource) => cache[resource] ?? [];
  String get navigationKey =>
      '${signedIn ? api?.session?['user']?['id'] : 'login'}:${store?.identity.storageId ?? ''}:$scopeHash';
  bool get freshIdentity {
    if (localOnly) return store != null;
    final time = DateTime.tryParse(
      api?.session?['verified_at'] as String? ?? '',
    );
    return time != null && DateTime.now().toUtc().difference(time).inDays < 7;
  }

  Api makeApi(String server, {Json? session}) => Api(
    server,
    vault,
    session: session,
    allowLocalHttp:
        kDebugMode && const bool.fromEnvironment('ALLOW_LOCAL_HTTP'),
  );

  Future<void> restore() async {
    if (localOnly) return _restoreLocal();
    try {
      final saved = await vault.readSession();
      if (saved == null || saved['access_token'] == null) return;
      api = makeApi(saved['server'] as String, session: saved);
      if (!freshIdentity) {
        await api!.close();
        api = null;
        await vault.writeSession(null);
        return;
      }
      companies = (saved['companies'] as List? ?? []).cast<Json>();
      if (saved['company_id'] != null) {
        await selectCompany(saved['company_id'] as String, register: false);
      }
    } catch (_) {
      status = 'LOCAL_STORAGE_UNAVAILABLE';
    }
    if (!_disposed) notifyListeners();
  }

  Future<void> _restoreLocal() async {
    if (busy || store != null) return;
    busy = true;
    status = '';
    notifyListeners();
    OfflineStore? opened;
    try {
      const identity = Identity('local://device', 'guest', 'local-workspace');
      await _localServices();
      if (workspaceRepository != null) {
        final pointer = await workspaceRepository!.pointer();
        localSlot = pointer['current'] as String;
        hasPreviousWorkspace = pointer['previous'] != null;
        opened = await workspaceRepository!.open(localSlot);
      } else if (storeOpener != null) {
        opened = await storeOpener!(identity);
      } else {
        final dir = await getApplicationSupportDirectory();
        final key = await (vault as SecureVault).databaseKey(
          identity.storageId,
        );
        opened = OfflineStore.encrypted(
          File('${dir.path}/${identity.storageId}.sqlite'),
          key,
          identity,
        );
      }
      final db = opened;
      await db.initialize();
      final catalog = NasCatalog(
        jsonDecode(await rootBundle.loadString('assets/nas/uz-2025.json'))
            as Json,
      );
      nas = NasStore(db, catalog);
      await nas!.initialize();
      await db.transaction(() async {
        if ((await db.records('company')).isEmpty) {
          await db.saveLocalRecord('company', {
            'id': identity.companyId,
            'name': 'Mening biznesim',
            'permissions': [
              'sales.create',
              'sales.discount',
              'inventory.read',
              'inventory.cost.read',
              'inventory.opening',
              'inventory.receipt',
              'inventory.write_off',
              'inventory.transfer',
              'inventory.adjustment',
              'cash.opening',
              'cash.transfer',
              'cash.manage',
              'debts.collect',
              'debts.pay',
              'expenses.write',
              'branches.write',
              'warehouses.write',
              'products.write',
              'customers.write',
              'suppliers.write',
            ],
          });
        }
        deviceId = await db.meta('device_id') ?? const Uuid().v4();
        await db.setMeta('device_id', deviceId);
      });
      store = db;
      backups?.attach(nas!);
      companies = await db.records('company');
      await reload();
    } catch (_) {
      backups?.source = null;
      nas = null;
      store = null;
      await opened?.close();
      status = 'LOCAL_STORAGE_UNAVAILABLE';
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> _localServices() async {
    if (workspaceRepository == null && storeOpener == null) {
      final dir = await getApplicationSupportDirectory();
      workspaceRepository = NasWorkspaceRepository(
        dir,
        NasSecureSecrets((vault as SecureVault).storage),
      );
    }
    if (workspaceRepository != null && backups == null) {
      final repository = workspaceRepository!;
      final service = NasBackupService(
        Directory('${repository.directory.path}/nas-backups'),
        repository.secrets,
        onChanged: () {
          if (!_disposed) notifyListeners();
        },
      );
      try {
        await service.initialize();
        backups = service;
        backupWarning = null;
      } catch (_) {
        backupWarning = 'NAS_BACKUP_IO';
      }
    }
  }

  Future<NasRestoreCandidate> prepareNasRestore(Json snapshot) async {
    if (!localOnly || busy || _restoreCandidate != null) {
      nasFail('NAS_RECOVERY_BUSY');
    }
    busy = true;
    notifyListeners();
    OfflineStore? fresh;
    String? slot;
    try {
      NasBackupCodec.validateSnapshot(snapshot);
      await _localServices();
      final repository = workspaceRepository;
      if (repository == null) nasFail('NAS_RECOVERY_PLATFORM');
      final previous = (await repository.pointer())['current'] as String;
      slot = await repository.newSlot();
      fresh = await repository.open(slot);
      await fresh.initialize();
      final catalog =
          nas?.catalog ??
          NasCatalog(
            jsonDecode(await rootBundle.loadString('assets/nas/uz-2025.json'))
                as Json,
          );
      final candidate = NasStore(fresh, catalog);
      await candidate.initialize();
      await candidate.importSnapshot(snapshot);
      final policies = await candidate.policies(),
          journal = await candidate.entries();
      final originalPolicies = (snapshot['policies'] as List).cast<Json>();
      if (canonicalJson(policies) != canonicalJson(originalPolicies) ||
          journal.length != (snapshot['journal'] as List).length) {
        nasFail('NAS_BACKUP_INVALID');
      }
      // Re-export checks the stored chain, not just the incoming envelope checksum.
      final verified = await candidate.exportSnapshot();
      if (canonicalJson(verified['journal']) !=
          canonicalJson(snapshot['journal'])) {
        nasFail('NAS_BACKUP_INVALID');
      }
      final name =
          policies.lastOrNull?['organization'] as String? ?? 'Mening biznesim';
      await fresh.saveLocalRecord('company', {
        'id': NasWorkspaceRepository.identity.companyId,
        'name': name,
        'permissions': _localPermissions,
      });
      final check = await fresh.customSelect('PRAGMA quick_check').get();
      if (check.length != 1 || check.single.data.values.single != 'ok') {
        nasFail('NAS_BACKUP_INVALID');
      }
      await fresh.customStatement('PRAGMA wal_checkpoint(TRUNCATE)');
      final result = NasRestoreCandidate(
        slot: slot,
        previousSlot: previous,
        store: fresh,
        nas: candidate,
        summary: {
          'organization': name,
          'created_at': snapshot['created_at'],
          'journal': journal.length,
          'policies': policies.length,
          'products': (await fresh.records('products')).length,
          'accounts': (await fresh.records('accounts')).length,
          'offbalance': (await candidate.offbalance()).length,
          'history': (await candidate.history()).length,
          'operation_types': (await fresh.records('operation_types')).length,
          'closed_through': await candidate.lockedThrough,
          'cash_balances': [
            for (final a in await fresh.records('accounts'))
              '${a['name']}: ${a['current_balance']} ${a['currency'] ?? 'UZS'}',
          ],
          'validated': true,
        },
      );
      _restoreCandidate = result;
      return result;
    } catch (_) {
      await fresh?.close();
      if (slot != null) await workspaceRepository?.discard(slot);
      rethrow;
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> cancelNasRestore(NasRestoreCandidate candidate) async {
    if (candidate.activated || _restoreCandidate != candidate) return;
    _restoreCandidate = null;
    await candidate.store.close();
    await workspaceRepository!.discard(candidate.slot);
  }

  Future<void> activateNasRestore(NasRestoreCandidate candidate) async {
    if (_restoreCandidate != candidate || candidate.activated || busy) {
      nasFail('NAS_RECOVERY_BUSY');
    }
    busy = true;
    notifyListeners();
    try {
      final old = store;
      // The pointer is the commit point. No active DB or key is overwritten.
      await workspaceRepository!.activate(
        candidate.slot,
        expected: candidate.previousSlot,
      );
      candidate.activated = true;
      _restoreCandidate = null;
      await backups?.close();
      backups = null;
      store = candidate.store;
      nas = candidate.nas;
      await nas!.activity.record(
        'RESTORE',
        'backup',
        'workspace',
        'Zaxiradan ish joyi tiklandi',
        after: {
          'organization':
              candidate.summary['organization'] ?? 'Oldingi ish joyi',
          'journal_count': (await nas!.entries()).length,
        },
      );
      localSlot = candidate.slot;
      hasPreviousWorkspace = true;
      status = '';
      deviceId = await store!.meta('device_id') ?? const Uuid().v4();
      await store!.setMeta('device_id', deviceId);
      await _localServices();
      backups?.attach(nas!);
      companies = await store!.records('company');
      await reload();
      await old?.close();
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> previousNasWorkspace() async {
    if (busy || _restoreCandidate != null || workspaceRepository == null) {
      nasFail('NAS_RECOVERY_BUSY');
    }
    final pointer = await workspaceRepository!.pointer();
    final previous = pointer['previous'] as String?;
    if (previous == null) nasFail('NAS_RECOVERY_PREVIOUS');
    final opened = await workspaceRepository!.open(previous);
    try {
      await opened.initialize();
      final catalog =
          nas?.catalog ??
          NasCatalog(
            jsonDecode(await rootBundle.loadString('assets/nas/uz-2025.json'))
                as Json,
          );
      final target = NasStore(opened, catalog);
      await target.initialize();
      await target.exportSnapshot();
      final candidate = NasRestoreCandidate(
        slot: previous,
        previousSlot: pointer['current'] as String,
        store: opened,
        nas: target,
        summary: {},
      );
      _restoreCandidate = candidate;
      await activateNasRestore(candidate);
    } catch (_) {
      if (store != opened) await opened.close();
      _restoreCandidate = null;
      rethrow;
    }
  }

  Future<void> createCatalog(String type, Json data) async {
    if (!localOnly) {
      await api!.request(
        'POST',
        '/api/v1/$type',
        company: store!.identity.companyId,
        body: data,
      );
      await sync();
      return;
    }
    const resources = {
      'branches': 'branches',
      'warehouses': 'warehouses',
      'products': 'products',
      'financial-accounts': 'accounts',
      'customers': 'customers',
      'suppliers': 'suppliers',
      'expense-categories': 'expense_categories',
    };
    final resource = resources[type];
    if (resource == null || store == null) {
      throw const ApiError('FORBIDDEN', 403);
    }
    if (type == 'financial-accounts') {
      final code =
          data['gl_account'] as String? ??
          (data['type'] == 'BANK' ? '5110' : '5010');
      if (nas!.catalog.accounts('2026-12-31')[code]?['postable'] != true ||
          !isCash(code)) {
        nasFail('NAS_ACCOUNT');
      }
      final currency = (data['currency'] as String? ?? 'UZS').toUpperCase();
      if (!RegExp(r'^[A-Z]{3}$').hasMatch(currency) ||
          (isForeignCash(code) ? currency == 'UZS' : currency != 'UZS')) {
        nasFail('NAS_FX_ANALYTIC');
      }
      data = {...data, 'gl_account': code, 'currency': currency};
    }
    if (type == 'products') {
      final code = inventoryAccount(data),
          unit = (data['unit'] as String? ?? 'dona').trim();
      if (unit.isEmpty || unit.length > 20) nasFail('NAS_CATALOG');
      data = {...data, 'inventory_account': code, 'unit': unit};
    }
    final name = (data['name'] as String? ?? '').trim();
    if (name.isEmpty || name.length > 200) nasFail('NAS_CATALOG');
    await store!.transaction(() async {
      final record = <String, dynamic>{
        ...data,
        'name': name,
        'id': const Uuid().v4(),
        'company_id': store!.identity.companyId,
        'version': 1,
        'is_active': true,
        if (type == 'financial-accounts') 'current_balance': '0',
      };
      await store!.saveLocalRecord(resource, record);
      await nas!.activity.record(
        'CREATE',
        resource,
        record['id'] as String,
        name,
        after: record,
      );
    });
    await reload();
  }

  Future<void> login(
    String server,
    String identifier,
    String password, {
    String? name,
  }) async {
    if (busy) return;
    busy = true;
    status = '';
    notifyListeners();
    Api? fresh;
    try {
      fresh = makeApi(server);
      if (name != null) {
        await fresh.raw(
          'POST',
          '/api/v1/auth/register',
          body: {
            'name': name.trim(),
            if (identifier.contains('@'))
              'email': identifier.trim()
            else
              'phone': identifier.trim(),
            'password': password,
          },
        );
      }
      final auth = await fresh.raw(
        'POST',
        '/api/v1/auth/login',
        body: {'identifier': identifier.trim(), 'password': password},
      );
      fresh.session = auth['data'] as Json;
      final me = await fresh.request('GET', '/api/v1/auth/me');
      final all = <Json>[];
      String? cursor;
      do {
        final page = await fresh.request(
          'GET',
          Uri(
            path: '/api/v1/companies',
            queryParameters: {'limit': '100', 'after': ?cursor},
          ).toString(),
        );
        all.addAll((page['data'] as List).cast<Json>());
        cursor = page['meta']?['next_cursor'] as String?;
      } while (cursor != null);
      fresh.session = {
        ...fresh.session!,
        'server': fresh.origin.toString(),
        'user': me['data'],
        'companies': all,
        'verified_at': DateTime.now().toUtc().toIso8601String(),
      };
      await api?.close();
      api = fresh;
      companies = all;
      await vault.writeSession(fresh.session);
      if (all.length == 1) await selectCompany(all.single['id'] as String);
    } catch (e) {
      await fresh?.close();
      if (identical(api, fresh)) api = null;
      status = e is ApiError
          ? e.code
          : e is FormatException
          ? e.message
          : 'CONNECTION_FAILED';
    } finally {
      busy = false;
      if (!_disposed) notifyListeners();
    }
  }

  Future<void> createCompany(String name) async {
    final r = await api!.request(
      'POST',
      '/api/v1/companies',
      body: {'name': name.trim()},
    );
    companies = [...companies, r['data'] as Json];
    await selectCompany(r['data']['id'] as String);
  }

  Future<void> selectCompany(String id, {bool register = true}) async {
    if (localOnly) {
      if (id != store?.identity.companyId) {
        throw const ApiError('NOT_FOUND', 404);
      }
      await reload();
      return;
    }
    if (syncing) throw const ApiError('SYNC_IN_PROGRESS', 409);
    _timer?.cancel();
    engine = null;
    await store?.close();
    store = null;
    cache = {};
    queue = [];
    scopeHash = '';
    final identity = Identity(
      api!.origin.toString(),
      api!.session!['user']['id'] as String,
      id,
    );
    if (storeOpener != null) {
      store = await storeOpener!(identity);
    } else {
      final dir = await getApplicationSupportDirectory();
      final key = await (vault as SecureVault).databaseKey(identity.storageId);
      store = OfflineStore.encrypted(
        File('${dir.path}/${identity.storageId}.sqlite'),
        key,
        identity,
      );
    }
    await store!.initialize();
    deviceId = await store!.meta('device_id') ?? const Uuid().v4();
    if (register) {
      try {
        await _register(id);
      } on ApiError catch (e) {
        if (e.code != 'DEVICE_REVOKED') rethrow;
        deviceId = const Uuid().v4();
        await _register(id);
      }
    }
    await store!.setMeta('device_id', deviceId);
    api!.session = {...api!.session!, 'company_id': id, 'companies': companies};
    await vault.writeSession(api!.session);
    engine = SyncEngine(store!, api!, deviceId);
    await reload();
    _timer = Timer.periodic(
      const Duration(seconds: 30),
      (_) => unawaited(sync()),
    );
    unawaited(sync());
  }

  Future<void> _register(String companyId) async {
    await api!.request(
      'POST',
      '/api/v1/devices',
      company: companyId,
      body: {
        'id': deviceId,
        'name': Platform.isIOS ? 'iPhone / iPad' : 'Android',
        'platform': Platform.isIOS ? 'ios' : 'android',
      },
    );
  }

  Future<void> reload() async {
    if (store == null) return;
    final next = <String, List<Json>>{};
    for (final resource in [
      'company',
      'branches',
      'warehouses',
      'products',
      'stocks',
      'accounts',
      'customers',
      'suppliers',
      'expense_categories',
      'operation_types',
      'debts',
    ]) {
      next[resource] = await store!.records(resource);
    }
    cache = next;
    queue = await store!.outbox();
    if (nas != null) {
      nasJournal = await nas!.entries();
      nasHistory = await nas!.history();
      nasPolicies = await nas!.policies();
      nasLockedThrough = await nas!.lockedThrough;
      backups?.schedule();
    }
    scopeHash = await store!.meta('scope') ?? '';
    if (!_disposed) notifyListeners();
  }

  Future<void> sync() =>
      _syncFuture ??= _sync().whenComplete(() => _syncFuture = null);
  Future<void> _sync() async {
    if (localOnly) {
      await reload();
      return;
    }
    if (engine == null || !signedIn || _disposed) return;
    syncing = true;
    notifyListeners();
    try {
      await engine!.run();
      online = true;
      status = '';
      api!.session = {
        ...api!.session!,
        'verified_at': DateTime.now().toUtc().toIso8601String(),
      };
      await vault.writeSession(api!.session);
    } catch (e) {
      online = false;
      status = e is ApiError ? e.code : 'OFFLINE';
      if (e is ApiError && {401, 403, 404}.contains(e.status)) {
        _timer?.cancel();
        await api?.close();
        await vault.writeSession(null);
      }
    } finally {
      syncing = false;
      await reload();
    }
  }

  Future<void> enqueue(
    String kind,
    Json payload, {
    String? resolves,
    String? reason,
  }) async {
    if (!signedIn || store == null || !freshIdentity) {
      await store?.purgeCache();
      await reload();
      throw const ApiError('LOGIN_REQUIRED', 401);
    }
    final command = newCommand(store!.identity, deviceId, kind, payload);
    if (localOnly) {
      if (resolves != null) nasFail('NAS_LEGACY_DRAFT');
      await nas!.execute(command);
      await reload();
      return;
    }
    if (resolves == null) {
      await store!.enqueue(command);
    } else {
      await store!.resolve(resolves, reason ?? '', replacement: command);
    }
    await reload();
    unawaited(sync());
  }

  Future<void> saveNasPolicy(Json policy) async {
    await nas!.savePolicy(policy);
    final current = company;
    if (current != null) {
      await store!.saveLocalRecord('company', {
        ...current,
        'name': policy['organization'],
      });
    }
    await reload();
  }

  Future<void> postNasManual(Json entry) async {
    await nas!.postManual(entry);
    await reload();
  }

  Future<void> postNasOffbalance(Json entry) async {
    await nas!.postOffbalance(entry);
    await reload();
  }

  Future<void> resolveQueuedOperation(String id, String reason) async {
    await store!.transaction(() async {
      final previous = (await store!.outbox())
          .where((r) => r['id'] == id)
          .firstOrNull;
      await store!.resolve(id, reason);
      if (localOnly) {
        await nas!.activity.record(
          'EDIT',
          'drafts',
          id,
          'Qoralama sabab bilan yopildi',
          before: {'status': previous?['status']},
          after: {'status': 'RESOLVED', 'reason': reason},
        );
      }
    });
    await reload();
  }

  Future<Json> saveNasOperationType(
    Json data, {
    String? id,
    int? expectedVersion,
  }) async {
    final result = await nas!.saveOperationType(
      data,
      id: id,
      expectedVersion: expectedVersion,
    );
    await reload();
    return result;
  }

  Future<void> updateNasCatalog(
    String resource,
    String id,
    Json data,
    int version,
  ) async {
    await nas!.updateCatalog(resource, id, data, version);
    await reload();
  }

  Future<void> correctNasOperation(
    Json original,
    String kind,
    Json payload,
    String reason,
  ) async {
    final command = newCommand(store!.identity, deviceId, kind, payload);
    await nas!.correctOperation(
      original['id'] as String,
      command,
      payloadHash(original),
      reason,
    );
    await reload();
  }

  Future<void> correctNasManual(
    Json original,
    Json entry,
    String reason,
  ) async {
    await nas!.correctManual(
      original['id'] as String,
      entry,
      payloadHash(original),
      reason,
    );
    await reload();
  }

  Future<void> recordNasActivity(
    String action,
    String resource,
    String id,
    String title, {
    Json? after,
  }) async {
    if (nas == null || !localOnly) return;
    await nas!.activity.record(action, resource, id, title, after: after);
    nasHistory = await nas!.history();
    if (!_disposed) notifyListeners();
  }

  Future<void> reverseNas(
    String id,
    String date,
    String document,
    String reason,
  ) async {
    await nas!.reverse(id, date, document, reason);
    await reload();
  }

  Future<void> closeNasYear(int year, String document, String reason) async {
    await nas!.closeYear(year, document, reason);
    await reload();
  }

  Future<void> closeNasMonth(
    String month,
    String document,
    String reason,
    String expectedSeal,
    bool reviewed,
  ) async {
    await nas!.closeMonth(
      month,
      document,
      reason,
      expectedSeal: expectedSeal,
      reviewed: reviewed,
    );
    await reload();
  }

  Future<void> logout() async {
    if (localOnly) return;
    if (syncing || busy) return;
    try {
      await api?.request('POST', '/api/v1/auth/logout');
    } catch (_) {
      /* Local sign-out still applies. */
    }
    _timer?.cancel();
    await api?.close();
    api = null;
    engine = null;
    await vault.writeSession(null);
    await store?.close();
    store = null;
    cache = {};
    queue = [];
    companies = [];
    scopeHash = '';
    status = '';
    online = false;
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    unawaited(api?.close());
    final db = store;
    unawaited(
      (_syncFuture ?? Future<void>.value()).whenComplete(() async {
        await backups?.close();
        final candidate = _restoreCandidate;
        if (candidate != null && !candidate.activated) {
          await candidate.store.close();
          await workspaceRepository?.discard(candidate.slot);
        }
        await db?.close();
      }),
    );
    super.dispose();
  }
}

const _localPermissions = [
  'sales.create',
  'sales.discount',
  'inventory.read',
  'inventory.cost.read',
  'inventory.opening',
  'inventory.receipt',
  'inventory.write_off',
  'inventory.transfer',
  'inventory.adjustment',
  'cash.opening',
  'cash.transfer',
  'cash.manage',
  'debts.collect',
  'debts.pay',
  'expenses.write',
  'branches.write',
  'warehouses.write',
  'products.write',
  'customers.write',
  'suppliers.write',
];
