// Dart models matching `../amic/amic/docs/openapi.json` (Amic HTTP & ActivityPub API 0.1.0).

class AmicUser {
  const AmicUser({
    required this.id,
    required this.username,
    required this.handle,
    required this.localHandle,
    required this.displayName,
    required this.bio,
    required this.actorId,
    required this.profileUrl,
    required this.authProvider,
    required this.role,
    required this.status,
    required this.discoverable,
    required this.selfImportEnabled,
    this.externalApId,
    this.externalHandle,
    this.externalHost,
    this.lastSelfImportAt,
    this.lastSelfImportError,
  });

  final int id;
  final String username;
  final String handle;
  final String localHandle;
  final String displayName;
  final String bio;
  final String actorId;
  final String profileUrl;
  final String authProvider;
  final String role;
  final String status;
  final bool discoverable;
  final bool selfImportEnabled;
  final String? externalApId;
  final String? externalHandle;
  final String? externalHost;
  final DateTime? lastSelfImportAt;
  final String? lastSelfImportError;

  factory AmicUser.fromJson(Map<String, dynamic> json) {
    return AmicUser(
      id: (json['id'] as num?)?.toInt() ?? 0,
      username: json['username'] as String? ?? '',
      handle: json['handle'] as String? ?? '',
      localHandle: json['local_handle'] as String? ?? '',
      displayName: json['display_name'] as String? ?? '',
      bio: json['bio'] as String? ?? '',
      actorId: json['actor_id'] as String? ?? '',
      profileUrl: json['profile_url'] as String? ?? '',
      authProvider: json['auth_provider'] as String? ?? 'local',
      role: json['role'] as String? ?? 'user',
      status: json['status'] as String? ?? 'active',
      discoverable: json['discoverable'] as bool? ?? true,
      selfImportEnabled: json['self_import_enabled'] as bool? ?? false,
      externalApId: json['external_ap_id'] as String?,
      externalHandle: json['external_handle'] as String?,
      externalHost: json['external_host'] as String?,
      lastSelfImportAt: json['last_self_import_at'] != null
          ? DateTime.tryParse(json['last_self_import_at'] as String)
          : null,
      lastSelfImportError: json['last_self_import_error'] as String?,
    );
  }
}

class AmicNote {
  const AmicNote({
    required this.id,
    required this.apId,
    required this.content,
    required this.publishedAt,
  });

  final int id;
  final String apId;
  final String content;
  final DateTime publishedAt;

  factory AmicNote.fromJson(Map<String, dynamic> json) {
    return AmicNote(
      id: (json['id'] as num?)?.toInt() ?? 0,
      apId: json['ap_id'] as String? ?? '',
      content: json['content'] as String? ?? '',
      publishedAt: DateTime.tryParse(json['published_at'] as String? ?? '') ??
          DateTime.now().toUtc(),
    );
  }
}

class AmicFollowRelation {
  const AmicFollowRelation({
    required this.actor,
    required this.state,
  });

  final String actor;
  final String state;

  factory AmicFollowRelation.fromJson(Map<String, dynamic> json) {
    return AmicFollowRelation(
      actor: json['actor'] as String? ?? '',
      state: json['state'] as String? ?? 'accepted',
    );
  }
}

class AmicMeResponse {
  const AmicMeResponse({
    required this.authenticated,
    this.user,
    this.csrfToken,
    this.followers = const [],
    this.following = const [],
    this.notes = const [],
  });

  final bool authenticated;
  final AmicUser? user;
  final String? csrfToken;
  final List<String> followers;
  final List<AmicFollowRelation> following;
  final List<AmicNote> notes;

  factory AmicMeResponse.fromJson(Map<String, dynamic> json) {
    return AmicMeResponse(
      authenticated: json['authenticated'] as bool? ?? false,
      user: json['user'] is Map<String, dynamic>
          ? AmicUser.fromJson(json['user'] as Map<String, dynamic>)
          : null,
      csrfToken: json['csrf_token'] as String?,
      followers: (json['followers'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      following: (json['following'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AmicFollowRelation.fromJson)
          .toList(),
      notes: (json['notes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AmicNote.fromJson)
          .toList(),
    );
  }
}

class AmicSuggestionItem {
  const AmicSuggestionItem({
    required this.suggestion,
    required this.confidence,
    required this.reasons,
  });

  final String suggestion;
  final double confidence;
  final List<String> reasons;

  factory AmicSuggestionItem.fromJson(Map<String, dynamic> json) {
    return AmicSuggestionItem(
      suggestion: json['suggestion'] as String? ?? '',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      reasons: (json['reason'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class AmicSuggestionCollection {
  const AmicSuggestionCollection({
    required this.personOfInterest,
    required this.totalItems,
    required this.items,
  });

  final String personOfInterest;
  final int totalItems;
  final List<AmicSuggestionItem> items;

  factory AmicSuggestionCollection.fromJson(Map<String, dynamic> json) {
    return AmicSuggestionCollection(
      personOfInterest: json['personOfInterest'] as String? ?? '',
      totalItems: (json['totalItems'] as num?)?.toInt() ?? 0,
      items: (json['orderedItems'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AmicSuggestionItem.fromJson)
          .toList(),
    );
  }
}

class AmicGraphNode {
  const AmicGraphNode({
    required this.id,
    required this.name,
    this.host,
    required this.langs,
    required this.topics,
    required this.inclination,
    required this.seed,
    required this.followed,
    required this.quality,
    required this.cluster,
  });

  final String id;
  final String name;
  final String? host;
  final List<String> langs;
  final List<String> topics;
  final String inclination;
  final bool seed;
  final bool followed;
  final double quality;
  final String cluster;

  factory AmicGraphNode.fromJson(Map<String, dynamic> json) {
    return AmicGraphNode(
      id: json['id'] as String? ?? '',
      name: json['name'] as String? ?? '',
      host: json['host'] as String?,
      langs: (json['langs'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      topics: (json['topics'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      inclination: json['inclination'] as String? ?? '',
      seed: json['seed'] as bool? ?? false,
      followed: json['followed'] as bool? ?? false,
      quality: (json['quality'] as num?)?.toDouble() ?? 0.0,
      cluster: json['cluster'] as String? ?? 'others',
    );
  }
}

class AmicGraphEdge {
  const AmicGraphEdge({
    required this.from,
    required this.to,
    required this.weight,
    required this.layers,
  });

  final String from;
  final String to;
  final double weight;
  final List<String> layers;

  factory AmicGraphEdge.fromJson(Map<String, dynamic> json) {
    return AmicGraphEdge(
      from: json['from'] as String? ?? '',
      to: json['to'] as String? ?? '',
      weight: (json['weight'] as num?)?.toDouble() ?? 0.0,
      layers: (json['layers'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
    );
  }
}

class AmicGraphSuggestion {
  const AmicGraphSuggestion({
    required this.actor,
    required this.confidence,
    required this.reasons,
    this.summary,
  });

  final String actor;
  final double confidence;
  final List<String> reasons;
  final String? summary;

  factory AmicGraphSuggestion.fromJson(Map<String, dynamic> json) {
    return AmicGraphSuggestion(
      actor: json['actor'] as String? ?? '',
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0.0,
      reasons: (json['reasons'] as List<dynamic>? ?? const [])
          .map((e) => e.toString())
          .toList(),
      summary: json['summary'] as String?,
    );
  }
}

class AmicGraphResponse {
  const AmicGraphResponse({
    required this.personOfInterest,
    required this.generatedAt,
    required this.nodes,
    required this.edges,
    required this.suggestions,
    this.note,
  });

  final String personOfInterest;
  final DateTime generatedAt;
  final List<AmicGraphNode> nodes;
  final List<AmicGraphEdge> edges;
  final List<AmicGraphSuggestion> suggestions;
  final String? note;

  factory AmicGraphResponse.fromJson(Map<String, dynamic> json) {
    return AmicGraphResponse(
      personOfInterest: json['personOfInterest'] as String? ?? '',
      generatedAt: DateTime.tryParse(json['generatedAt'] as String? ?? '') ??
          DateTime.now().toUtc(),
      nodes: (json['nodes'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AmicGraphNode.fromJson)
          .toList(),
      edges: (json['edges'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AmicGraphEdge.fromJson)
          .toList(),
      suggestions: (json['suggestions'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AmicGraphSuggestion.fromJson)
          .toList(),
      note: json['note'] as String?,
    );
  }
}

class AmicSearchActor {
  const AmicSearchActor({
    required this.id,
    this.username,
    required this.host,
    required this.label,
  });

  final String id;
  final String? username;
  final String host;
  final String label;

  factory AmicSearchActor.fromJson(Map<String, dynamic> json) {
    return AmicSearchActor(
      id: json['id'] as String? ?? '',
      username: json['username'] as String?,
      host: json['host'] as String? ?? '',
      label: json['label'] as String? ?? '',
    );
  }
}

class AmicHistoryItem {
  const AmicHistoryItem({
    required this.id,
    required this.kind,
    required this.query,
    required this.label,
    this.insertedAt,
    this.metadata = const {},
  });

  final int id;
  final String kind;
  final String query;
  final String label;
  final DateTime? insertedAt;
  final Map<String, dynamic> metadata;

  factory AmicHistoryItem.fromJson(Map<String, dynamic> json) {
    return AmicHistoryItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      kind: json['kind'] as String? ?? '',
      query: json['query'] as String? ?? '',
      label: json['label'] as String? ?? '',
      insertedAt: json['inserted_at'] != null
          ? DateTime.tryParse(json['inserted_at'] as String)
          : null,
      metadata: json['metadata'] as Map<String, dynamic>? ?? const {},
    );
  }
}

class AmicApprovedItem {
  const AmicApprovedItem({
    required this.actor,
    this.handle = '',
    this.note,
    this.approvedAt,
  });

  final String actor;
  final String handle;
  final String? note;
  final DateTime? approvedAt;

  Map<String, dynamic> toJson() => {
        'actor': actor,
        if (handle.isNotEmpty) 'handle': handle,
        if (note != null) 'note': note,
        if (approvedAt != null) 'approvedAt': approvedAt!.toUtc().toIso8601String(),
      };

  factory AmicApprovedItem.fromJson(Map<String, dynamic> json) {
    return AmicApprovedItem(
      actor: json['actor'] as String? ?? '',
      handle: json['handle'] as String? ?? '',
      note: json['note'] as String?,
      approvedAt: json['approvedAt'] != null
          ? DateTime.tryParse(json['approvedAt'] as String)
          : null,
    );
  }
}

class AmicApprovedDocument {
  const AmicApprovedDocument({
    required this.format,
    required this.exportedAt,
    required this.actor,
    required this.handle,
    required this.items,
  });

  final String format;
  final DateTime exportedAt;
  final String actor;
  final String handle;
  final List<AmicApprovedItem> items;

  Map<String, dynamic> toJson() => {
        'format': format,
        'exportedAt': exportedAt.toUtc().toIso8601String(),
        'actor': actor,
        'handle': handle,
        'items': items.map((e) => e.toJson()).toList(),
      };

  factory AmicApprovedDocument.fromJson(Map<String, dynamic> json) {
    return AmicApprovedDocument(
      format: json['format'] as String? ?? 'amic-approved-suggestions/1',
      exportedAt: DateTime.tryParse(json['exportedAt'] as String? ?? '') ??
          DateTime.now().toUtc(),
      actor: json['actor'] as String? ?? '',
      handle: json['handle'] as String? ?? '',
      items: (json['items'] as List<dynamic>? ?? const [])
          .whereType<Map<String, dynamic>>()
          .map(AmicApprovedItem.fromJson)
          .toList(),
    );
  }
}

class AmicWhyNot {
  const AmicWhyNot({
    required this.personOfInterest,
    required this.actor,
    required this.suggested,
    this.reason,
    required this.message,
  });

  final String personOfInterest;
  final String actor;
  final bool suggested;
  final String? reason;
  final String message;

  factory AmicWhyNot.fromJson(Map<String, dynamic> json) {
    return AmicWhyNot(
      personOfInterest: json['personOfInterest'] as String? ?? '',
      actor: json['actor'] as String? ?? '',
      suggested: json['suggested'] as bool? ?? false,
      reason: json['reason'] as String?,
      message: json['message'] as String? ?? '',
    );
  }
}

class AmicSummary {
  const AmicSummary({
    required this.actors,
    required this.follows,
    required this.topics,
    required this.languages,
    required this.hosts,
  });

  final int actors;
  final int follows;
  final Map<String, int> topics;
  final Map<String, int> languages;
  final Map<String, int> hosts;

  factory AmicSummary.fromJson(Map<String, dynamic> json) {
    Map<String, int> parseIntMap(dynamic raw) {
      if (raw is! Map) return const {};
      return raw.map((k, v) => MapEntry(k.toString(), (v as num).toInt()));
    }

    return AmicSummary(
      actors: (json['actors'] as num?)?.toInt() ?? 0,
      follows: (json['follows'] as num?)?.toInt() ?? 0,
      topics: parseIntMap(json['topics']),
      languages: parseIntMap(json['languages']),
      hosts: parseIntMap(json['hosts']),
    );
  }
}
