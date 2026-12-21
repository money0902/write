/// 分类
class Category {
  final int? id;
  final String? uuid;
  final String userId;
  final String name;
  final int color;
  final int sortOrder;
  final String createdAt;
  final String updatedAt;

  Category({
    this.id,
    this.uuid,
    required this.userId,
    required this.name,
    this.color = 0xFF2F5D50,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
  });

  Category copyWith({
    int? id,
    String? uuid,
    String? userId,
    String? name,
    int? color,
    int? sortOrder,
    String? createdAt,
    String? updatedAt,
  }) =>
      Category(
        id: id ?? this.id,
        uuid: uuid ?? this.uuid,
        userId: userId ?? this.userId,
        name: name ?? this.name,
        color: color ?? this.color,
        sortOrder: sortOrder ?? this.sortOrder,
        createdAt: createdAt ?? this.createdAt,
        updatedAt: updatedAt ?? this.updatedAt,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'user_id': userId,
        'name': name,
        'color': color,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory Category.fromMap(Map<String, dynamic> m) => Category(
        id: m['id'] as int?,
        uuid: m['uuid'] as String?,
        userId: m['user_id'] as String,
        name: m['name'] as String,
        color: m['color'] as int? ?? 0xFF2F5D50,
        sortOrder: m['sort_order'] as int? ?? 0,
        createdAt: m['created_at'] as String,
        updatedAt: m['updated_at'] as String? ?? m['created_at'] as String,
      );

  Map<String, dynamic> toRemote() => {
        'id': uuid,
        'user_id': userId,
        'name': name,
        'color': color,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };
}

/// 标签
class Tag {
  final int? id;
  final String? uuid;
  final String userId;
  final String name;
  final String createdAt;

  Tag({
    this.id,
    this.uuid,
    required this.userId,
    required this.name,
    required this.createdAt,
  });

  Tag copyWith({int? id, String? uuid, String? userId, String? name, String? createdAt}) => Tag(
        id: id ?? this.id,
        uuid: uuid ?? this.uuid,
        userId: userId ?? this.userId,
        name: name ?? this.name,
        createdAt: createdAt ?? this.createdAt,
      );

  Map<String, dynamic> toMap() => {
        if (id != null) 'id': id,
        'uuid': uuid,
        'user_id': userId,
        'name': name,
        'created_at': createdAt,
      };

  factory Tag.fromMap(Map<String, dynamic> m) => Tag(
        id: m['id'] as int?,
        uuid: m['uuid'] as String?,
        userId: m['user_id'] as String,
        name: m['name'] as String,
        createdAt: m['created_at'] as String,
      );

  Map<String, dynamic> toRemote() => {
        'id': uuid,
        'user_id': userId,
        'name': name,
        'created_at': createdAt,
      };
}
