/// One shop this account owns or works in.
class ShopInfo {
  final String id;
  final String name;
  final String ownerName;
  final String phone;
  final String city;

  /// A small picture as base64 text ('' = no logo).
  final String logo;

  final String ownerUid;
  final String joinCode;

  /// True for the owner, false for staff.
  final bool isOwner;

  /// The owner deleted this shop (it can still be brought back).
  final bool isDeleted;

  const ShopInfo({
    required this.id,
    required this.name,
    this.ownerName = '',
    this.phone = '',
    this.city = '',
    this.logo = '',
    this.ownerUid = '',
    this.joinCode = '',
    this.isOwner = false,
    this.isDeleted = false,
  });

  String get roleLabel => isOwner ? 'Owner' : 'Staff';

  /// From the cloud document `shops/{id}`.
  factory ShopInfo.fromCloud(
    String id,
    Map<String, Object?> data, {
    required String me,
  }) {
    String text(String key) => (data[key] as String?) ?? '';
    return ShopInfo(
      id: id,
      name: text('name'),
      ownerName: text('ownerName'),
      phone: text('phone'),
      city: text('city'),
      logo: text('logo'),
      ownerUid: text('ownerUid'),
      joinCode: text('joinCode'),
      isOwner: data['ownerUid'] == me,
      isDeleted: data['deletedAt'] != null,
    );
  }

  /// The parts the owner may fill in and change.
  Map<String, Object?> toCloudDetails() => {
    'name': name,
    'ownerName': ownerName,
    'phone': phone,
    'city': city,
    'logo': logo,
  };

  Map<String, Object?> toJson() => {
    ...toCloudDetails(),
    'ownerUid': ownerUid,
    'joinCode': joinCode,
    'isOwner': isOwner,
    'isDeleted': isDeleted,
  };

  factory ShopInfo.fromJson(String id, Map<String, Object?> json) => ShopInfo(
    id: id,
    name: (json['name'] as String?) ?? 'Shop',
    ownerName: (json['ownerName'] as String?) ?? '',
    phone: (json['phone'] as String?) ?? '',
    city: (json['city'] as String?) ?? '',
    logo: (json['logo'] as String?) ?? '',
    ownerUid: (json['ownerUid'] as String?) ?? '',
    joinCode: (json['joinCode'] as String?) ?? '',
    isOwner: json['isOwner'] == true,
    isDeleted: json['isDeleted'] == true,
  );

  ShopInfo copyWith({
    String? name,
    String? ownerName,
    String? phone,
    String? city,
    String? logo,
    bool? isDeleted,
  }) => ShopInfo(
    id: id,
    name: name ?? this.name,
    ownerName: ownerName ?? this.ownerName,
    phone: phone ?? this.phone,
    city: city ?? this.city,
    logo: logo ?? this.logo,
    ownerUid: ownerUid,
    joinCode: joinCode,
    isOwner: isOwner,
    isDeleted: isDeleted ?? this.isDeleted,
  );
}
