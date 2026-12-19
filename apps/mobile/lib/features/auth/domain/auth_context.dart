class UserProfile {
  const UserProfile({
    required this.uid,
    required this.displayName,
    required this.cityId,
    required this.areaId,
    required this.locale,
    required this.status,
    required this.consentVersion,
    this.avatarId = 'panda',
    this.address = '',
    this.profileCompleted = true,
  });

  final String uid;
  final String displayName;
  final String cityId;
  final String areaId;
  final String locale;
  final String status;
  final String consentVersion;
  final String avatarId;
  final String address;
  final bool profileCompleted;

  factory UserProfile.fromMap(Map<String, dynamic> map) {
    return UserProfile(
      uid: map['uid'] as String,
      avatarId: map['avatarId'] as String? ?? 'panda',
      address: map['address'] as String? ?? '',
      profileCompleted: map['profileCompleted'] == true,
      displayName: map['displayName'] as String? ?? 'KhanaShare User',
      cityId: map['cityId'] as String? ?? 'islamabad',
      areaId: map['areaId'] as String? ?? 'f10',
      locale: map['locale'] as String? ?? 'en',
      status: map['status'] as String? ?? 'ACTIVE',
      consentVersion: map['consentVersion'] as String? ?? 'v1',
    );
  }
}

class OrgMembership {
  const OrgMembership({
    required this.orgId,
    required this.orgName,
    required this.orgType,
    required this.memberRole,
    required this.permissions,
  });

  final String orgId;
  final String orgName;
  final String orgType;
  final String memberRole;
  final List<String> permissions;

  factory OrgMembership.fromMap(Map<String, dynamic> map) {
    return OrgMembership(
      orgId: map['orgId'] as String,
      orgName: map['orgName'] as String,
      orgType: map['orgType'] as String,
      memberRole: map['memberRole'] as String,
      permissions: List<String>.from(map['permissions'] as List? ?? const []),
    );
  }
}

class AdminAccessState {
  const AdminAccessState({required this.active, required this.capabilities});

  final bool active;
  final List<String> capabilities;

  factory AdminAccessState.fromMap(Map<String, dynamic>? map) {
    if (map == null) {
      return const AdminAccessState(active: false, capabilities: []);
    }
    return AdminAccessState(
      active: map['active'] == true,
      capabilities: List<String>.from(map['capabilities'] as List? ?? const []),
    );
  }
}

enum DashboardKind { consumer, organization, admin }

class DashboardSelection {
  const DashboardSelection.consumer()
    : kind = DashboardKind.consumer,
      orgId = null;

  const DashboardSelection.organization(this.orgId)
    : kind = DashboardKind.organization;

  const DashboardSelection.admin() : kind = DashboardKind.admin, orgId = null;

  final DashboardKind kind;
  final String? orgId;
}

class AppSessionContext {
  const AppSessionContext({
    required this.profile,
    required this.memberships,
    required this.adminAccess,
    this.isGuest = false,
  });

  final UserProfile? profile;
  final List<OrgMembership> memberships;
  final AdminAccessState adminAccess;
  final bool isGuest;

  bool get isAuthenticated => profile != null;
  bool get isAdmin => adminAccess.active;
}
