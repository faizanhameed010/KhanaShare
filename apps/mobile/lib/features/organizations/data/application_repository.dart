import 'dart:async';
import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uuid/uuid.dart';

import '../../../app/firebase_bootstrap.dart';

final applicationRepositoryProvider = Provider<ApplicationRepository>((ref) {
  return FirebaseApplicationRepository();
});

class OrgApplicationSummary {
  const OrgApplicationSummary({
    required this.id,
    required this.applicantUid,
    required this.requestedOrgType,
    required this.displayName,
    required this.cityId,
    required this.areaId,
    required this.status,
    required this.version,
    this.fields = const {},
    this.userFacingReason,
    this.approvedOrgId,
  });

  final String id;
  final String applicantUid;
  final String requestedOrgType;
  final String displayName;
  final String cityId;
  final String areaId;
  final String status;
  final int version;
  final Map<String, dynamic> fields;
  final String? userFacingReason;
  final String? approvedOrgId;

  factory OrgApplicationSummary.fromDoc(
    DocumentSnapshot<Map<String, dynamic>> doc,
  ) {
    final data = doc.data()!;
    final fields = Map<String, dynamic>.from(
      data['submittedFields'] as Map? ?? const {},
    );
    return OrgApplicationSummary(
      fields: fields,
      id: doc.id,
      applicantUid: data['applicantUid'] as String? ?? '',
      requestedOrgType: data['requestedOrgType'] as String? ?? '',
      displayName: fields['displayName'] as String? ?? 'Unnamed',
      cityId: fields['cityId'] as String? ?? '',
      areaId: fields['areaId'] as String? ?? '',
      status: data['status'] as String? ?? '',
      version: (data['version'] as num?)?.toInt() ?? 1,
      userFacingReason: data['userFacingReason'] as String?,
      approvedOrgId: data['approvedOrgId'] as String?,
    );
  }
}

abstract class ApplicationRepository {
  Stream<List<OrgApplicationSummary>> watchMyApplications(String uid);
  Stream<List<OrgApplicationSummary>> watchPendingApplicationsForAdmin();
  Future<String> uploadEvidence({
    required String kind,
    required String mimeType,
    required Uint8List bytes,
  });
  Future<String> submitApplication({
    String? applicationId,
    required String requestedOrgType,
    required Map<String, dynamic> submittedFields,
    required List<String> evidenceIds,
  });
  Future<void> withdrawApplication(String appId, int expectedVersion);
  Future<void> reviewApplication({
    required String appId,
    required String decision,
    required String reason,
    required int expectedVersion,
  });
}

class FirebaseApplicationRepository implements ApplicationRepository {
  FirebaseApplicationRepository({
    FirebaseFirestore? firestore,
    FirebaseFunctions? functions,
    FirebaseStorage? storage,
  }) : _db = firestore ?? appFirestore,
       _functions = functions ?? appFunctions,
       _storage = storage ?? appStorage;

  final FirebaseFirestore _db;
  final FirebaseFunctions _functions;
  final FirebaseStorage _storage;
  static const _uuid = Uuid();

  @override
  Stream<List<OrgApplicationSummary>> watchMyApplications(String uid) {
    return _db
        .collection('applications')
        .where('applicantUid', isEqualTo: uid)
        .orderBy('updatedAt', descending: true)
        .limit(20)
        .snapshots()
        .map((snap) => snap.docs.map(OrgApplicationSummary.fromDoc).toList());
  }

  @override
  Stream<List<OrgApplicationSummary>> watchPendingApplicationsForAdmin() {
    return _db
        .collection('applications')
        .where('status', whereIn: ['SUBMITTED', 'UNDER_REVIEW'])
        .orderBy('submittedAt', descending: false)
        .limit(20)
        .snapshots()
        .map((snap) => snap.docs.map(OrgApplicationSummary.fromDoc).toList());
  }

  @override
  Future<String> uploadEvidence({
    required String kind,
    required String mimeType,
    required Uint8List bytes,
  }) async {
    final prep = await _functions
        .httpsCallable('prepareUpload')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'kind': kind,
          'mimeType': mimeType,
          'byteSize': bytes.length,
        });
    final uploadId = prep.data['uploadId'] as String;
    final storagePath = prep.data['storagePath'] as String;

    await _storage
        .ref(storagePath)
        .putData(bytes, SettableMetadata(contentType: mimeType));

    final fin = await _functions
        .httpsCallable('finalizeEvidence')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'uploadId': uploadId,
        });
    final id = fin.data['evidenceId'] as String;
    if (fin.data['status'] != 'VERIFIED') {
      final status = await _db
          .collection('evidence')
          .doc(id)
          .snapshots()
          .map((doc) => doc.data()?['scanStatus'])
          .firstWhere((value) => value != null && value != 'PENDING')
          .timeout(const Duration(minutes: 2), onTimeout: () => 'TIMEOUT');
      if (status != 'VERIFIED') {
        throw StateError(
          status == 'TIMEOUT'
              ? 'Scanning is taking too long. Please try again later.'
              : 'This document could not be verified.',
        );
      }
    }
    return id;
  }

  @override
  Future<String> submitApplication({
    String? applicationId,
    required String requestedOrgType,
    required Map<String, dynamic> submittedFields,
    required List<String> evidenceIds,
  }) async {
    final res = await _functions
        .httpsCallable('submitApplication')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'applicationId': ?applicationId,
          'requestedOrgType': requestedOrgType,
          'submittedFields': submittedFields,
          'evidenceIds': evidenceIds,
        });
    return res.data['applicationId'] as String;
  }

  @override
  Future<void> withdrawApplication(String appId, int expectedVersion) async {
    await _functions
        .httpsCallable('withdrawApplication')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'applicationId': appId,
          'expectedVersion': expectedVersion,
        });
  }

  @override
  Future<void> reviewApplication({
    required String appId,
    required String decision,
    required String reason,
    required int expectedVersion,
  }) async {
    await _functions
        .httpsCallable('reviewApplication')
        .call<Map<String, dynamic>>({
          'requestId': _uuid.v4(),
          'applicationId': appId,
          'decision': decision,
          'reason': reason,
          'expectedVersion': expectedVersion,
        });
  }
}
