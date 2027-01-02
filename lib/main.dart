import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:video_player/video_player.dart';
import 'package:path_provider/path_provider.dart';
import 'package:open_filex/open_filex.dart';

const String kPushWorkerUrl =
    'https://baatcheet-mud-f132.ganeshchatterjee629977.workers.dev';
const String kSaathiAiUrl =
    'https://saathiai-2b5c.ganeshchatterjee629977.workers.dev/';
const String kCloudinaryCloud = 'uegtveea';
const String kCloudinaryPreset = 'baatcheet_upload';
const int kAppVersionCode = 1;
const String kAppVersionName = '1.0.0';
const String kDefaultApkUrl =
    'https://github.com/ganeshchatterjee629977-hash/Talkizy/releases/latest/download/Talkizy.apk';

final FlutterLocalNotificationsPlugin _localNotif =
    FlutterLocalNotificationsPlugin();

const AndroidNotificationChannel _talkizyChannel = AndroidNotificationChannel(
  'talkizy_messages',
  'Talkizy Notifications',
  description: 'Alerts for messages, posts, and updates in Talkizy.',
  importance: Importance.high,
);

@pragma('vm:entry-point')
Future<void> _firebaseBgHandler(RemoteMessage message) async {
  try {
    await Firebase.initializeApp();
  } catch (_) {}
}

class PushService {
  static String? _cachedToken;
  static bool _inited = false;

  static Future<void> initForUser(String uid) async {
    try {
      if (!_inited) {
        _inited = true;
        const androidInit = AndroidInitializationSettings('@mipmap/ic_launcher');
        await _localNotif.initialize(
          const InitializationSettings(android: androidInit),
        );
        await _localNotif
            .resolvePlatformSpecificImplementation<
                AndroidFlutterLocalNotificationsPlugin>()
            ?.createNotificationChannel(_talkizyChannel);

        FirebaseMessaging.onMessage.listen((RemoteMessage msg) {
          final n = msg.notification;
          if (n != null) {
            showLocalBanner(
              title: n.title ?? 'Talkizy',
              body: n.body ?? 'New notification',
            );
          }
        });
      }

      final fcm = FirebaseMessaging.instance;
      await fcm.requestPermission(alert: true, badge: true, sound: true);
      final token = await fcm.getToken();
      if (token != null && token.isNotEmpty) {
        _cachedToken = token;
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'fcmTokens': FieldValue.arrayUnion([token]),
          'lastTokenAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }

      fcm.onTokenRefresh.listen((newToken) async {
        _cachedToken = newToken;
        await FirebaseFirestore.instance.collection('users').doc(uid).set({
          'fcmTokens': FieldValue.arrayUnion([newToken]),
          'lastTokenAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      });
    } catch (_) {}
  }

  static Future<void> showLocalBanner({
    required String title,
    required String body,
  }) async {
    try {
      final id = DateTime.now().millisecondsSinceEpoch.remainder(100000);
      await _localNotif.show(
        id,
        title,
        body,
        NotificationDetails(
          android: AndroidNotificationDetails(
            _talkizyChannel.id,
            _talkizyChannel.name,
            channelDescription: _talkizyChannel.description,
            importance: Importance.high,
            priority: Priority.high,
            icon: '@mipmap/ic_launcher',
          ),
        ),
      );
    } catch (_) {}
  }

  static Future<String> sendTestNotification(String uid) async {
    await showLocalBanner(
      title: 'Talkizy Test Alert',
      body: 'Local notification working! Checking FCM push...',
    );
    try {
      final token = _cachedToken ?? await FirebaseMessaging.instance.getToken();
      if (token == null || token.isEmpty) {
        return 'Local alert shown (FCM token unavailable right now).';
      }
      final res = await http
          .post(
            Uri.parse(kPushWorkerUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'tokens': [token],
              'title': 'Talkizy Push Working!',
              'body': 'FCM push connected via Cloudflare Worker.',
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode == 200) {
        return 'Test notification & FCM push sent!';
      }
      return 'Local alert shown (Worker HTTP ${res.statusCode}).';
    } catch (_) {
      return 'Local alert shown (network busy for FCM check).';
    }
  }

  static Future<void> notifyPeer({
    required String peerUid,
    required String title,
    required String body,
  }) async {
    try {
      final snap = await FirebaseFirestore.instance
          .collection('users')
          .doc(peerUid)
          .get();
      final d = docMap(snap);
      final raw = d['fcmTokens'];
      final tokens = <String>[];
      if (raw is List) {
        for (final t in raw) {
          final s = t.toString().trim();
          if (s.isNotEmpty) tokens.add(s);
        }
      }
      final single = strVal(d, ['fcmToken']);
      if (single.isNotEmpty && !tokens.contains(single)) tokens.add(single);
      if (tokens.isEmpty) return;

      await http
          .post(
            Uri.parse(kPushWorkerUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({
              'tokens': tokens,
              'title': title,
              'body': body,
            }),
          )
          .timeout(const Duration(seconds: 8));
    } catch (_) {}
  }
}

Future<String?> uploadToCloudinary(XFile file, {bool isVideo = false}) async {
  try {
    final resource = isVideo ? 'video' : 'image';
    final uri = Uri.parse(
        'https://api.cloudinary.com/v1_1/$kCloudinaryCloud/$resource/upload');
    final req = http.MultipartRequest('POST', uri)
      ..fields['upload_preset'] = kCloudinaryPreset
      ..files.add(await http.MultipartFile.fromPath('file', file.path));
    final streamed = await req.send().timeout(const Duration(seconds: 60));
    final body = await streamed.stream.bytesToString();
    if (streamed.statusCode >= 200 && streamed.statusCode < 300) {
      final decoded = jsonDecode(body);
      if (decoded is Map && decoded['secure_url'] != null) {
        return decoded['secure_url'].toString();
      }
    }
    return null;
  } catch (_) {
    return null;
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  ErrorWidget.builder = (FlutterErrorDetails details) => Container(
        margin: const EdgeInsets.all(12),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(
          color: const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: const Color(0x33FFFFFF)),
        ),
        child: Text(
          'Item skipped: ${details.exceptionAsString().split('\n').first}',
          style: const TextStyle(color: Color(0xFF94A3B8), fontSize: 12),
        ),
      );
  await Firebase.initializeApp();
  FirebaseMessaging.onBackgroundMessage(_firebaseBgHandler);
  FirebaseFirestore.instance.settings = const Settings(
    persistenceEnabled: true,
    cacheSizeBytes: Settings.CACHE_SIZE_UNLIMITED,
  );
  runApp(const TalkizyApp());
}

Map<String, dynamic> docMap(DocumentSnapshot doc) {
  final raw = doc.data();
  if (raw is Map<String, dynamic>) return raw;
  return <String, dynamic>{};
}

String strVal(Map<String, dynamic> m, List<String> keys,
    [String fallback = '']) {
  for (final k in keys) {
    final v = m[k];
    if (v != null && v.toString().trim().isNotEmpty) return v.toString().trim();
  }
  return fallback;
}

int toEpochMs(dynamic v) {
  if (v is Timestamp) return v.millisecondsSinceEpoch;
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is DateTime) return v.millisecondsSinceEpoch;
  if (v is String) {
    final n = int.tryParse(v);
    if (n != null) return n;
    final dt = DateTime.tryParse(v);
    if (dt != null) return dt.millisecondsSinceEpoch;
  }
  return 0;
}

String fmtTime(dynamic createdAt, dynamic clientTs) {
  final ms =
      toEpochMs(createdAt) > 0 ? toEpochMs(createdAt) : toEpochMs(clientTs);
  if (ms <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final m = dt.minute.toString().padLeft(2, '0');
  final ap = dt.hour >= 12 ? 'PM' : 'AM';
  return '$h:$m $ap';
}

String dmRoomId(String a, String b) {
  final ids = [a, b]..sort();
  return '${ids[0]}_${ids[1]}';
}

BoxDecoration glassBox(
        {double radius = 20, Color color = const Color(0x14FFFFFF)}) =>
    BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: const Color(0x26FFFFFF)),
    );

Widget smartImage(String src, {double? height, BoxFit fit = BoxFit.cover}) {
  if (src.startsWith('http')) {
    return Image.network(
      src,
      height: height,
      width: double.infinity,
      fit: fit,
      errorBuilder: (_, __, ___) => const SizedBox.shrink(),
    );
  }
  if (src.startsWith('data:image') && src.contains(',')) {
    try {
      final bytes = base64Decode(src.split(',').last.trim());
      return Image.memory(
        bytes,
        height: height,
        width: double.infinity,
        fit: fit,
        errorBuilder: (_, __, ___) => const SizedBox.shrink(),
      );
    } catch (_) {
      return const SizedBox.shrink();
    }
  }
  return const SizedBox.shrink();
}

Widget userAvatar(String name, String photo, {double radius = 20}) {
  final ch = name.isNotEmpty ? name[0].toUpperCase() : '?';
  if (photo.startsWith('http')) {
    return CircleAvatar(
      radius: radius,
      backgroundColor: const Color(0xFF4F46E5),
      backgroundImage: NetworkImage(photo),
      onBackgroundImageError: (_, __) {},
    );
  }
  if (photo.startsWith('data:image') && photo.contains(',')) {
    try {
      return CircleAvatar(
        radius: radius,
        backgroundColor: const Color(0xFF4F46E5),
        backgroundImage: MemoryImage(base64Decode(photo.split(',').last.trim())),
      );
    } catch (_) {}
  }
  return CircleAvatar(
    radius: radius,
    backgroundColor: const Color(0xFF6366F1),
    child: Text(ch,
        style: TextStyle(
            fontWeight: FontWeight.bold,
            fontSize: radius * 0.8,
            color: Colors.white)),
  );
}

final ValueNotifier<ThemeMode> talkizyThemeMode =
    ValueNotifier<ThemeMode>(ThemeMode.dark);
bool talkizyAlertSound = true;

class TalkizyApp extends StatelessWidget {
  const TalkizyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: talkizyThemeMode,
      builder: (_, mode, __) => MaterialApp(
        title: 'Talkizy',
        debugShowCheckedModeBanner: false,
        themeMode: mode,
        theme: ThemeData(
          brightness: Brightness.light,
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFFF0F2F5),
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF06B6D4),
            brightness: Brightness.light,
          ),
        ),
        darkTheme: ThemeData(
          brightness: Brightness.dark,
          useMaterial3: true,
          scaffoldBackgroundColor: const Color(0xFF060913),
          colorScheme: ColorScheme.fromSeed(
            seedColor: const Color(0xFF06B6D4),
            brightness: Brightness.dark,
          ),
        ),
      home: StreamBuilder<User?>(
        stream: FirebaseAuth.instance.authStateChanges(),
        builder: (context, snap) {
          if (snap.connectionState == ConnectionState.waiting) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          if (snap.data != null) {
            return TalkizyShell(user: snap.data!);
          }
          return const AuthScreen();
        },
      ),
      ),
    );
  }
}

class AuthScreen extends StatefulWidget {
  const AuthScreen({super.key});

  @override
  State<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends State<AuthScreen> {
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  bool _isSignup = false;
  bool _busy = false;
  String? _err;

  Future<void> _submit() async {
    final email = _email.text.trim();
    final pass = _pass.text.trim();
    if (email.isEmpty || pass.length < 6) {
      setState(() => _err = 'Valid email & 6+ char password required.');
      return;
    }
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      if (_isSignup) {
        final cred = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: pass);
        final name = _name.text.trim().isEmpty
            ? email.split('@').first
            : _name.text.trim();
        await cred.user?.updateDisplayName(name);
        await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .set({
          'name': name,
          'email': email,
          'bio': 'Hey there! I am using Talkizy.',
          'isOnline': true,
          'lastSeen': DateTime.now().millisecondsSinceEpoch,
        }, SetOptions(merge: true));
      } else {
        await FirebaseAuth.instance
            .signInWithEmailAndPassword(email: email, password: pass);
      }
    } on FirebaseAuthException catch (e) {
      if (mounted) setState(() => _err = e.message ?? 'Auth failed.');
    } catch (e) {
      if (mounted) setState(() => _err = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF060913), Color(0xFF0F172A), Color(0xFF082F49)],
          ),
        ),
        child: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(22),
              child: Container(
                padding: const EdgeInsets.all(22),
                decoration: glassBox(radius: 26),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: const LinearGradient(
                          colors: [Color(0xFF6366F1), Color(0xFF06B6D4)],
                        ),
                      ),
                      child: const Center(
                        child: Text('t',
                            style: TextStyle(
                                fontSize: 40,
                                fontWeight: FontWeight.w900,
                                color: Colors.white)),
                      ),
                    ),
                    const SizedBox(height: 12),
                    const Text('Talkizy',
                        style: TextStyle(
                            fontSize: 28, fontWeight: FontWeight.w800)),
                    const SizedBox(height: 4),
                    Text(
                      _isSignup ? 'Create your account' : 'Sign in to continue',
                      style: const TextStyle(color: Color(0xFF94A3B8)),
                    ),
                    const SizedBox(height: 18),
                    if (_isSignup) ...[
                      TextField(
                        controller: _name,
                        decoration: const InputDecoration(
                          labelText: 'Full Name',
                          prefixIcon: Icon(Icons.person_outline),
                        ),
                      ),
                      const SizedBox(height: 10),
                    ],
                    TextField(
                      controller: _email,
                      keyboardType: TextInputType.emailAddress,
                      decoration: const InputDecoration(
                        labelText: 'Email',
                        prefixIcon: Icon(Icons.email_outlined),
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _pass,
                      obscureText: true,
                      decoration: const InputDecoration(
                        labelText: 'Password',
                        prefixIcon: Icon(Icons.lock_outline),
                      ),
                    ),
                    if (_err != null) ...[
                      const SizedBox(height: 10),
                      Text(_err!,
                          style: const TextStyle(
                              color: Colors.redAccent, fontSize: 13)),
                    ],
                    const SizedBox(height: 18),
                    SizedBox(
                      width: double.infinity,
                      height: 48,
                      child: FilledButton(
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const SizedBox(
                                width: 20,
                                height: 20,
                                child: CircularProgressIndicator(
                                    strokeWidth: 2, color: Colors.white))
                            : Text(_isSignup ? 'Sign Up' : 'Login'),
                      ),
                    ),
                    TextButton(
                      onPressed: () => setState(() {
                        _isSignup = !_isSignup;
                        _err = null;
                      }),
                      child: Text(_isSignup
                          ? 'Already have an account? Login'
                          : 'New here? Create account'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class TalkizyShell extends StatefulWidget {
  final User user;
  const TalkizyShell({super.key, required this.user});

  @override
  State<TalkizyShell> createState() => _TalkizyShellState();
}

class _TalkizyShellState extends State<TalkizyShell> {
  // 0 = Home, 1 = Reels, 2 = Chats/Friends, 3 = Profile
  int _tab = 0;
  int _feedFilter = 0; // 0 = For You, 1 = Following
  int _chatFilter = 0; // 0 = Inbox, 1 = Online, 2 = Global
  int _profileSubTab = 0; // 0 = Posts, 1 = Reels, 2 = Saved
  String _search = '';
  bool _showSearch = false;
  String _myBio = 'Hey there! I am using Talkizy.';
  String _myHandle = '';
  String _myWork = '';
  String _myCity = '';
  String _myNote = '';
  int _myFollowers = 0;
  int _myFollowing = 0;
  final Set<String> _following = <String>{};
  final Set<String> _connectedPeers = <String>{};
  final Set<String> _savedIds = <String>{};
  final Map<String, String> _userPhotos = <String, String>{};
  final Map<String, String> _userNames = <String, String>{};
  final ImagePicker _picker = ImagePicker();
  StreamSubscription<QuerySnapshot>? _usersSub;
  StreamSubscription<QuerySnapshot>? _dmsSub;

  String get _myName =>
      _userNames[widget.user.uid] ??
      widget.user.displayName ??
      (widget.user.email ?? 'Talkizy User').split('@').first;

  String get _myPhoto =>
      _userPhotos[widget.user.uid] ?? widget.user.photoURL ?? '';

  String get _displayHandle => _myHandle.isNotEmpty
      ? _myHandle
      : _myName.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');

  @override
  void initState() {
    super.initState();
    PushService.initForUser(widget.user.uid);
    Future.delayed(const Duration(seconds: 2), () {
      if (mounted) _checkForAppUpdate();
    });
    FirebaseFirestore.instance.collection('users').doc(widget.user.uid).set({
      'isOnline': true,
      'lastSeen': DateTime.now().millisecondsSinceEpoch,
    }, SetOptions(merge: true));

    _usersSub = FirebaseFirestore.instance
        .collection('users')
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final photos = <String, String>{};
      final names = <String, String>{};
      for (final doc in snap.docs) {
        final d = docMap(doc);
        final p = strVal(d, ['photoURL', 'avatar', 'photo']);
        final n = strVal(d, ['name', 'displayName', 'username', 'email']);
        if (p.isNotEmpty) photos[doc.id] = p;
        if (n.isNotEmpty) names[doc.id] = n;
        if (doc.id == widget.user.uid) {
          final b = strVal(d, ['bio', 'status']);
          final hd = strVal(d, ['username', 'handle']);
          final wk = strVal(d, ['work', 'job']);
          final ct = strVal(d, ['city', 'location', 'livesIn']);
          final nt = strVal(d, ['note']);
          final flw = d['followers'] is List ? (d['followers'] as List).length : 0;
          final flg = d['following'] is List ? (d['following'] as List).length : 0;
          if (b.isNotEmpty) _myBio = b;
          _myHandle = hd;
          _myWork = wk;
          _myCity = ct;
          _myNote = nt;
          _myFollowers = flw;
          _myFollowing = flg;
        }
      }
      setState(() {
        _userPhotos
          ..clear()
          ..addAll(photos);
        _userNames
          ..clear()
          ..addAll(names);
      });
    }, onError: (_) {});

    _dmsSub = FirebaseFirestore.instance
        .collection('dms')
        .snapshots()
        .listen((snap) {
      if (!mounted) return;
      final myUid = widget.user.uid;
      final peers = <String>{};
      for (final doc in snap.docs) {
        final parts = doc.id.split('_');
        if (parts.length == 2) {
          if (parts[0] == myUid) peers.add(parts[1]);
          if (parts[1] == myUid) peers.add(parts[0]);
        }
      }
      setState(() {
        _connectedPeers
          ..clear()
          ..addAll(peers);
      });
    }, onError: (_) {});
  }

  @override
  void dispose() {
    _usersSub?.cancel();
    _dmsSub?.cancel();
    super.dispose();
  }

  String _photoFor(String uid, String fallback) {
    final cached = _userPhotos[uid];
    if (cached != null && cached.isNotEmpty) return cached;
    return fallback;
  }

  String _nameFor(String uid, String fallback) {
    final cached = _userNames[uid];
    if (cached != null && cached.isNotEmpty) return cached;
    return fallback;
  }

  String _lastSeenText(dynamic lastSeen, bool online) {
    if (online) return 'Online now';
    final ms = toEpochMs(lastSeen);
    if (ms <= 0) return 'Tap to open chat';
    final diff = DateTime.now().difference(DateTime.fromMillisecondsSinceEpoch(ms));
    if (diff.inMinutes < 1) return 'Just now';
    if (diff.inMinutes < 60) return 'Last seen ${diff.inMinutes}m ago';
    if (diff.inHours < 24) return 'Last seen ${diff.inHours}h ago';
    return 'Last seen ${diff.inDays}d ago';
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _circleHeaderBtn(IconData icon, VoidCallback onTap) {
    return InkWell(
      borderRadius: BorderRadius.circular(22),
      onTap: onTap,
      child: Container(
        width: 38,
        height: 38,
        decoration: BoxDecoration(
          color: const Color(0xFF1A2233),
          shape: BoxShape.circle,
          border: Border.all(color: const Color(0xFF2D3952)),
        ),
        child: Icon(icon, color: Colors.white, size: 19),
      ),
    );
  }

  Future<void> _toggleLike(String postId, List likes) async {
    final uid = widget.user.uid;
    final ref = FirebaseFirestore.instance.collection('posts').doc(postId);
    if (likes.contains(uid)) {
      await ref.update({'likes': FieldValue.arrayRemove([uid])});
    } else {
      await ref.update({'likes': FieldValue.arrayUnion([uid])});
    }
  }

  Future<void> _deletePost(String postId) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Delete Post?'),
        content: const Text('This post will be removed permanently.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          TextButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete',
                  style: TextStyle(color: Colors.redAccent))),
        ],
      ),
    );
    if (ok == true) {
      await FirebaseFirestore.instance.collection('posts').doc(postId).delete();
      _toast('Post deleted.');
    }
  }

  void _openEditPost(String postId, String currentText) {
    final ctrl = TextEditingController(text: currentText);
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            18, 18, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Edit Post',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 3,
              autofocus: true,
              decoration: InputDecoration(
                filled: true,
                fillColor: const Color(0x14FFFFFF),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              height: 44,
              child: FilledButton(
                onPressed: () async {
                  await FirebaseFirestore.instance
                      .collection('posts')
                      .doc(postId)
                      .update({'text': ctrl.text.trim()});
                  if (ctx.mounted) Navigator.pop(ctx);
                  _toast('Post updated!');
                },
                child: const Text('Save'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _createStory() async {
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 78,
        maxWidth: 1280,
      );
      if (picked == null) return;
      _toast('Uploading story...');
      final url = await uploadToCloudinary(picked, isVideo: false);
      if (url == null || url.isEmpty) {
        _toast('Story upload failed. Try again.');
        return;
      }
      await FirebaseFirestore.instance.collection('posts').add({
        'type': 'story',
        'authorId': widget.user.uid,
        'authorName': _myName,
        'authorPhoto': _myPhoto,
        'text': '',
        'image': url,
        'videoUrl': '',
        'likes': [],
        'comments': [],
        'createdAt': FieldValue.serverTimestamp(),
        'clientTs': DateTime.now().millisecondsSinceEpoch,
      });
      _toast('Story posted!');
    } catch (_) {
      _toast('Could not open gallery.');
    }
  }

  void _openCreateChooser() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Create',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _quickActionTile(
                      Icons.edit_note_rounded,
                      'New Post',
                      const Color(0xFF3B82F6),
                      () {
                        Navigator.pop(ctx);
                        _openCreatePost();
                      },
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _quickActionTile(
                      Icons.add_photo_alternate_outlined,
                      'Add Story',
                      const Color(0xFFA78BFA),
                      () {
                        Navigator.pop(ctx);
                        _createStory();
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              _quickActionTile(
                Icons.movie_creation_outlined,
                'Upload Reel',
                const Color(0xFFEC4899),
                () {
                  Navigator.pop(ctx);
                  _openCreatePost(startVideo: true);
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _quickActionTile(
      IconData icon, String title, Color color, VoidCallback onTap,
      {String? badge}) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
        decoration: BoxDecoration(
          color: const Color(0xFF151C2B),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF253047)),
        ),
        child: Row(
          children: [
            Icon(icon, color: color, size: 22),
            const SizedBox(width: 10),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 13.5)),
            ),
            if (badge != null)
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(badge,
                    style: const TextStyle(
                        fontSize: 9.5,
                        fontWeight: FontWeight.w800,
                        color: Colors.white)),
              ),
          ],
        ),
      ),
    );
  }

  void _openCreatePost({bool startVideo = false}) {
    final ctrl = TextEditingController();
    XFile? pickedFile;
    bool isVideo = startVideo;
    bool uploading = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              18, 18, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(startVideo ? 'Upload Reel' : 'Create Post',
                  style: const TextStyle(
                      fontSize: 18, fontWeight: FontWeight.bold)),
              const SizedBox(height: 12),
              TextField(
                controller: ctrl,
                maxLines: 3,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: "What's on your mind?",
                  filled: true,
                  fillColor: const Color(0x14FFFFFF),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
              Row(
                children: [
                  OutlinedButton.icon(
                    onPressed: uploading
                        ? null
                        : () async {
                            final f = await _picker.pickImage(
                              source: ImageSource.gallery,
                              imageQuality: 80,
                              maxWidth: 1440,
                            );
                            if (f != null) {
                              setSheet(() {
                                pickedFile = f;
                                isVideo = false;
                              });
                            }
                          },
                    icon: const Icon(Icons.photo_library_outlined, size: 18),
                    label: const Text('Photo'),
                  ),
                  const SizedBox(width: 10),
                  OutlinedButton.icon(
                    onPressed: uploading
                        ? null
                        : () async {
                            final f = await _picker.pickVideo(
                              source: ImageSource.gallery,
                              maxDuration: const Duration(seconds: 60),
                            );
                            if (f != null) {
                              setSheet(() {
                                pickedFile = f;
                                isVideo = true;
                              });
                            }
                          },
                    icon: const Icon(Icons.videocam_outlined, size: 18),
                    label: const Text('Reel'),
                  ),
                ],
              ),
              if (pickedFile != null) ...[
                const SizedBox(height: 8),
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  decoration: glassBox(radius: 12),
                  child: Row(
                    children: [
                      Icon(isVideo ? Icons.videocam : Icons.image,
                          color: const Color(0xFF06B6D4), size: 18),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(pickedFile!.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 12.5)),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        onPressed: uploading
                            ? null
                            : () => setSheet(() => pickedFile = null),
                        icon: const Icon(Icons.close, size: 18),
                      ),
                    ],
                  ),
                ),
              ],
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                height: 46,
                child: FilledButton.icon(
                  onPressed: uploading
                      ? null
                      : () async {
                          final text = ctrl.text.trim();
                          if (text.isEmpty && pickedFile == null) return;
                          setSheet(() => uploading = true);
                          String imageUrl = '';
                          String videoUrl = '';
                          if (pickedFile != null) {
                            final uploaded = await uploadToCloudinary(
                                pickedFile!,
                                isVideo: isVideo);
                            if (uploaded == null || uploaded.isEmpty) {
                              setSheet(() => uploading = false);
                              _toast('Media upload failed. Try again.');
                              return;
                            }
                            if (isVideo) {
                              videoUrl = uploaded;
                            } else {
                              imageUrl = uploaded;
                            }
                          }
                          await FirebaseFirestore.instance
                              .collection('posts')
                              .add({
                            'authorId': widget.user.uid,
                            'authorName': _myName,
                            'authorPhoto': _myPhoto,
                            'text': text,
                            'image': imageUrl,
                            'videoUrl': videoUrl,
                            'likes': [],
                            'comments': [],
                            'createdAt': FieldValue.serverTimestamp(),
                            'clientTs': DateTime.now().millisecondsSinceEpoch,
                          });
                          if (ctx.mounted) Navigator.pop(ctx);
                          _toast(
                              isVideo ? 'Reel published!' : 'Post published!');
                        },
                  icon: uploading
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.white))
                      : const Icon(Icons.send_rounded),
                  label: Text(uploading ? 'Uploading...' : 'Post'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openComments(String postId, List comments) {
    final ctrl = TextEditingController();
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => Padding(
        padding: EdgeInsets.fromLTRB(
            16, 16, 16, MediaQuery.of(ctx).viewInsets.bottom + 16),
        child: SizedBox(
          height: 360,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Comments (${comments.length})',
                  style: const TextStyle(
                      fontSize: 17, fontWeight: FontWeight.bold)),
              const SizedBox(height: 10),
              Expanded(
                child: comments.isEmpty
                    ? const Center(
                        child: Text('No comments yet. Say something!',
                            style: TextStyle(color: Color(0xFF94A3B8))))
                    : ListView.builder(
                        itemCount: comments.length,
                        itemBuilder: (_, i) {
                          final raw = comments[i];
                          final c = raw is Map ? raw : <String, dynamic>{};
                          final cid = (c['authorId'] ?? '').toString();
                          final author = _nameFor(
                              cid, (c['authorName'] ?? 'User').toString());
                          final photo = _photoFor(
                              cid, (c['authorPhoto'] ?? '').toString());
                          final txt = (c['text'] ?? '').toString();
                          return ListTile(
                            contentPadding: EdgeInsets.zero,
                            leading: userAvatar(author, photo, radius: 16),
                            title: Text(author,
                                style: const TextStyle(
                                    fontSize: 13, fontWeight: FontWeight.bold)),
                            subtitle: Text(txt,
                                style: const TextStyle(
                                    color: Color(0xFFE2E8F0))),
                          );
                        },
                      ),
              ),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: ctrl,
                      decoration: InputDecoration(
                        hintText: 'Write a comment...',
                        filled: true,
                        fillColor: const Color(0x14FFFFFF),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(22),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: () async {
                      final txt = ctrl.text.trim();
                      if (txt.isEmpty) return;
                      ctrl.clear();
                      await FirebaseFirestore.instance
                          .collection('posts')
                          .doc(postId)
                          .update({
                        'comments': FieldValue.arrayUnion([
                          {
                            'authorId': widget.user.uid,
                            'authorName': _myName,
                            'authorPhoto': _myPhoto,
                            'text': txt,
                            'createdAt': DateTime.now().millisecondsSinceEpoch,
                          }
                        ]),
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      _toast('Comment added!');
                    },
                    icon: const Icon(Icons.send_rounded, size: 18),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openStoryViewer(String author, String photo, String imageUrl) {
    showDialog(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(14),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(22),
          child: Stack(
            children: [
              SizedBox(
                height: 520,
                width: double.infinity,
                child: smartImage(imageUrl, height: 520, fit: BoxFit.contain),
              ),
              Positioned(
                top: 12,
                left: 12,
                right: 12,
                child: Row(
                  children: [
                    userAvatar(author, photo, radius: 16),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(author,
                          style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              color: Colors.white)),
                    ),
                    IconButton(
                      onPressed: () => Navigator.pop(ctx),
                      icon: const Icon(Icons.close, color: Colors.white),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openSaathiAi() {
    Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => const SaathiAiScreen()),
    );
  }

  void _openGlobalChat() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => GlobalChatScreen(
          myUid: widget.user.uid,
          myName: _myName,
        ),
      ),
    );
  }

  Future<void> _downloadAndInstallApk(String apkUrl) async {
    double progress = 0;
    String statusText = 'Starting download...';
    bool failed = false;
    StateSetter? dlgSet;

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setDlg) {
          dlgSet = setDlg;
          return AlertDialog(
            backgroundColor: const Color(0xFF0F172A),
            shape:
                RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            title: const Row(
              children: [
                Icon(Icons.downloading_rounded, color: Color(0xFF22D3EE)),
                SizedBox(width: 10),
                Text('Updating Talkizy',
                    style: TextStyle(fontWeight: FontWeight.w800)),
              ],
            ),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                LinearProgressIndicator(
                  value: progress > 0 && progress <= 1 ? progress : null,
                  minHeight: 8,
                  borderRadius: BorderRadius.circular(8),
                  color: const Color(0xFF22D3EE),
                  backgroundColor: const Color(0xFF1E293B),
                ),
                const SizedBox(height: 12),
                Text(statusText,
                    style: TextStyle(
                        fontSize: 13,
                        color: failed
                            ? Colors.redAccent
                            : const Color(0xFFCBD5E1))),
              ],
            ),
            actions: [
              if (failed)
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Close'),
                ),
            ],
          );
        },
      ),
    );

    try {
      final dir = await getTemporaryDirectory();
      final file = File('${dir.path}/Talkizy_update.apk');
      if (await file.exists()) await file.delete();

      final client = http.Client();
      try {
        final req = http.Request('GET', Uri.parse(apkUrl));
        final res = await client.send(req);
        if (res.statusCode < 200 || res.statusCode >= 300) {
          throw Exception('Server returned ${res.statusCode}');
        }
        final total = res.contentLength ?? 0;
        int received = 0;
        final sink = file.openWrite();
        await for (final chunk in res.stream) {
          sink.add(chunk);
          received += chunk.length;
          if (total > 0) {
            final p = received / total;
            final pct = (p * 100).clamp(0, 100).toStringAsFixed(0);
            final mbR = (received / (1024 * 1024)).toStringAsFixed(1);
            final mbT = (total / (1024 * 1024)).toStringAsFixed(1);
            dlgSet?.call(() {
              progress = p;
              statusText = 'Downloading... $pct% ($mbR / $mbT MB)';
            });
          } else {
            final mbR = (received / (1024 * 1024)).toStringAsFixed(1);
            dlgSet?.call(() {
              statusText = 'Downloading... $mbR MB';
            });
          }
        }
        await sink.flush();
        await sink.close();
      } finally {
        client.close();
      }

      if (!mounted) return;
      Navigator.pop(context); // close progress dialog
      final openRes = await OpenFilex.open(
        file.path,
        type: 'application/vnd.android.package-archive',
      );
      if (openRes.type != ResultType.done && mounted) {
        _toast('Tap to install update: ${openRes.message}');
      }
    } catch (e) {
      failed = true;
      dlgSet?.call(() {
        statusText = 'Download failed: $e';
      });
    }
  }

  Future<void> _checkForAppUpdate() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('app_config')
          .doc('latest')
          .get();
      if (!doc.exists || !mounted) return;
      final d = doc.data() ?? <String, dynamic>{};
      final latestCode = d['versionCode'] is num
          ? (d['versionCode'] as num).toInt()
          : int.tryParse((d['versionCode'] ?? '0').toString()) ?? 0;
      if (latestCode <= kAppVersionCode) return;
      final vName = (d['versionName'] ?? 'New').toString();
      final notes =
          (d['changelog'] ?? 'Bug fixes and performance improvements.')
              .toString();
      final url = (d['apkUrl'] ?? kDefaultApkUrl).toString().trim();
      final force = d['forceUpdate'] == true;
      if (!mounted) return;
      showDialog(
        context: context,
        barrierDismissible: !force,
        builder: (ctx) => AlertDialog(
          backgroundColor: const Color(0xFF0F172A),
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              const Icon(Icons.system_update_rounded,
                  color: Color(0xFF22D3EE)),
              const SizedBox(width: 10),
              Expanded(
                child: Text('Update Ready (v$vName)',
                    style: const TextStyle(fontWeight: FontWeight.w800)),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(notes, style: const TextStyle(color: Color(0xFFCBD5E1))),
              const SizedBox(height: 10),
              const Text(
                'Update Now dabate hi app ke andar download hoga aur seedha Install popup khulega!',
                style: TextStyle(fontSize: 12, color: Color(0xFF34D399)),
              ),
            ],
          ),
          actions: [
            if (!force)
              TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Later'),
              ),
            FilledButton.icon(
              icon: const Icon(Icons.download_rounded, size: 18),
              label: const Text('Update Now'),
              onPressed: () {
                Navigator.pop(ctx);
                _downloadAndInstallApk(url);
              },
            ),
          ],
        ),
      );
    } catch (_) {}
  }

  void _openMenuSettings() {
    Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => MenuSettingsScreen(
          uid: widget.user.uid,
          userName: _myName,
          onOpenChats: () => setState(() => _tab = 2),
          onOpenReels: () => setState(() => _tab = 1),
          onOpenSaved: () => setState(() {
            _tab = 3;
            _profileSubTab = 2;
          }),
          onOpenStory: _createStory,
          onOpenReel: () => _openCreatePost(startVideo: true),
          onOpenEditProfile: _openEditProfile,
          onOpenSaathi: _openSaathiAi,
          onOpenPrivacy: _openPrivacy,
        ),
      ),
    );
  }

  void _openPrivacy() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => const Padding(
        padding: EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Privacy, Terms & Guidelines',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            SizedBox(height: 10),
            Text(
              'Talkizy stores your messages, profile, and posts securely in Firebase. Do not share passwords, OTPs, or sensitive personal info publicly. Respect other users and report abuse.',
              style: TextStyle(color: Color(0xFFCBD5E1), height: 1.45),
            ),
            SizedBox(height: 14),
            Text('App Version: Talkizy Phase 2 (Flutter Native)',
                style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12)),
          ],
        ),
      ),
    );
  }

  void _openNoteEditor() {
    final ctrl = TextEditingController(text: _myNote);
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Update Your Note'),
        content: TextField(
          controller: ctrl,
          maxLength: 30,
          decoration: const InputDecoration(hintText: 'Share a short status...'),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel')),
          FilledButton(
            onPressed: () async {
              final nt = ctrl.text.trim();
              await FirebaseFirestore.instance
                  .collection('users')
                  .doc(widget.user.uid)
                  .set({'note': nt}, SetOptions(merge: true));
              if (ctx.mounted) Navigator.pop(ctx);
              _toast('Note updated!');
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
  }

  Widget _homeTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .limit(60)
          .snapshots(),
      builder: (context, snap) {
        final rawDocs =
            snap.hasData ? snap.data!.docs : <QueryDocumentSnapshot>[];
        final docs = rawDocs.toList()
          ..sort((a, b) {
            final ma = docMap(a);
            final mb = docMap(b);
            final ta = toEpochMs(ma['createdAt']) > 0
                ? toEpochMs(ma['createdAt'])
                : toEpochMs(ma['clientTs']);
            final tb = toEpochMs(mb['createdAt']) > 0
                ? toEpochMs(mb['createdAt'])
                : toEpochMs(mb['clientTs']);
            return tb.compareTo(ta);
          });

        // STRICTLY real Stories only (type == 'story'), deduplicated
        final seenStoryKeys = <String>{};
        final stories = docs.where((doc) {
          final d = docMap(doc);
          final img = strVal(d, ['image', 'mediaUrl']);
          if (strVal(d, ['type']) != 'story' || img.isEmpty) return false;
          final key = '${strVal(d, ['authorId', 'uid'])}|$img';
          if (seenStoryKeys.contains(key)) return false;
          seenStoryKeys.add(key);
          return true;
        }).take(12).toList();

        final feed = docs.where((doc) {
          final d = docMap(doc);
          if (strVal(d, ['type']) == 'story') return false;
          if (_feedFilter == 1) {
            final aid = strVal(d, ['authorId', 'uid']);
            return _following.contains(aid) || aid == widget.user.uid;
          }
          return true;
        }).toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 6, 12, 100),
          children: [
            if (_showSearch) ...[
              TextField(
                onChanged: (v) =>
                    setState(() => _search = v.trim().toLowerCase()),
                decoration: InputDecoration(
                  hintText: 'Search posts or people...',
                  prefixIcon: const Icon(Icons.search),
                  filled: true,
                  fillColor: const Color(0xFF151C2B),
                  contentPadding: const EdgeInsets.symmetric(vertical: 10),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(22),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 10),
            ],

            // BaatCheet v90 Stories Strip
            SizedBox(
              height: 162,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: stories.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (_, i) {
                  if (i == 0) {
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: _createStory,
                      child: Container(
                        width: 108,
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(18),
                          color: const Color(0xFF121826),
                          border: Border.all(
                              color: const Color(0xFF6366F1), width: 1.8),
                        ),
                        clipBehavior: Clip.antiAlias,
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            if (_myPhoto.isNotEmpty)
                              smartImage(_myPhoto, height: 112)
                            else
                              Container(
                                decoration: const BoxDecoration(
                                  gradient: LinearGradient(
                                    colors: [
                                      Color(0xFF1E1B4B),
                                      Color(0xFF0E7490),
                                    ],
                                  ),
                                ),
                              ),
                            Positioned(
                              left: 0,
                              right: 0,
                              bottom: 0,
                              child: Container(
                                color: const Color(0xCC0D1320),
                                padding:
                                    const EdgeInsets.fromLTRB(6, 18, 6, 8),
                                child: const Text('Your Story',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(
                                        fontSize: 12,
                                        fontWeight: FontWeight.w700,
                                        color: Colors.white)),
                              ),
                            ),
                            Positioned(
                              bottom: 28,
                              left: 0,
                              right: 0,
                              child: Center(
                                child: Container(
                                  width: 30,
                                  height: 30,
                                  decoration: BoxDecoration(
                                    color: const Color(0xFF3B82F6),
                                    shape: BoxShape.circle,
                                    border: Border.all(
                                        color: const Color(0xFF0D1320),
                                        width: 2.5),
                                  ),
                                  child: const Icon(Icons.add,
                                      color: Colors.white, size: 18),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    );
                  }
                  final sd = docMap(stories[i - 1]);
                  final sid = strVal(sd, ['authorId', 'uid']);
                  final name = _nameFor(
                      sid, strVal(sd, ['authorName', 'name'], 'Story'));
                  final photo =
                      _photoFor(sid, strVal(sd, ['authorPhoto', 'avatar']));
                  final img = strVal(sd, ['image', 'mediaUrl']);
                  return InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: () => _openStoryViewer(name, photo, img),
                    child: Container(
                      width: 108,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                            color: const Color(0xFF06B6D4), width: 2),
                      ),
                      clipBehavior: Clip.antiAlias,
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          smartImage(img, height: 162),
                          Positioned(
                            top: 8,
                            left: 8,
                            child: Container(
                              padding: const EdgeInsets.all(2),
                              decoration: const BoxDecoration(
                                shape: BoxShape.circle,
                                color: Color(0xFF06B6D4),
                              ),
                              child: userAvatar(name, photo, radius: 14),
                            ),
                          ),
                          Positioned(
                            left: 0,
                            right: 0,
                            bottom: 0,
                            child: Container(
                              padding:
                                  const EdgeInsets.fromLTRB(6, 16, 6, 7),
                              decoration: const BoxDecoration(
                                gradient: LinearGradient(
                                  begin: Alignment.topCenter,
                                  end: Alignment.bottomCenter,
                                  colors: [Colors.transparent, Colors.black87],
                                ),
                              ),
                              child: Text(name,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  textAlign: TextAlign.center,
                                  style: const TextStyle(
                                      fontSize: 11.5,
                                      fontWeight: FontWeight.w700,
                                      color: Colors.white)),
                            ),
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),
            ),
            const SizedBox(height: 12),

            // Full-width Segmented Capsule: For You | Following
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFF141B29),
                borderRadius: BorderRadius.circular(24),
                border: Border.all(color: const Color(0xFF243046)),
              ),
              child: Row(
                children: [
                  for (final entry in [(0, 'For You'), (1, 'Following')])
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => setState(() => _feedFilter = entry.$1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(20),
                            color: _feedFilter == entry.$1
                                ? const Color(0xFF253047)
                                : Colors.transparent,
                          ),
                          child: Text(
                            entry.$2,
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              fontWeight: FontWeight.w700,
                              fontSize: 13.5,
                              color: _feedFilter == entry.$1
                                  ? Colors.white
                                  : const Color(0xFF94A3B8),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 12),

            if (snap.connectionState == ConnectionState.waiting && feed.isEmpty)
              const Padding(
                padding: EdgeInsets.all(32),
                child: Center(child: CircularProgressIndicator()),
              )
            else if (feed.isEmpty)
              Container(
                padding: const EdgeInsets.all(24),
                decoration: glassBox(radius: 20),
                child: const Center(
                  child: Text('No posts yet.',
                      style: TextStyle(color: Color(0xFF94A3B8))),
                ),
              )
            else
              ...feed.map((doc) => _postCard(doc)),
          ],
        );
      },
    );
  }

  Widget _postCard(QueryDocumentSnapshot doc) {
    final d = docMap(doc);
    final authorId = strVal(d, ['authorId', 'uid']);
    final isMine = authorId == widget.user.uid;
    final author = _nameFor(
        authorId, strVal(d, ['authorName', 'name', 'username'], 'User'));
    final avatar =
        _photoFor(authorId, strVal(d, ['authorPhoto', 'avatar', 'photo']));
    final text = strVal(d, ['text', 'caption', 'body']);
    final img = strVal(d, ['image', 'mediaUrl']);
    final videoUrl = strVal(d, ['videoUrl']);
    final timeStr = fmtTime(d['createdAt'], d['clientTs']);
    final likes = d['likes'] is List ? (d['likes'] as List) : <dynamic>[];
    final liked = likes.contains(widget.user.uid);
    final comments =
        d['comments'] is List ? (d['comments'] as List) : <dynamic>[];
    final isSaved = _savedIds.contains(doc.id);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: const Color(0xFF131926),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFF232E44)),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 10, 10),
            child: Row(
              children: [
                userAvatar(author, avatar, radius: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(author,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                    fontWeight: FontWeight.w700, fontSize: 15)),
                          ),
                          const SizedBox(width: 4),
                          const Icon(Icons.verified,
                              color: Color(0xFF3B82F6), size: 15),
                        ],
                      ),
                      Row(
                        children: [
                          if (timeStr.isNotEmpty)
                            Text('$timeStr · ',
                                style: const TextStyle(
                                    color: Color(0xFF94A3B8), fontSize: 11)),
                          const Icon(Icons.public,
                              color: Color(0xFF94A3B8), size: 12),
                        ],
                      ),
                    ],
                  ),
                ),
                if (isMine) ...[
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _openEditPost(doc.id, text),
                    icon: const Icon(Icons.edit_outlined,
                        color: Color(0xFF94A3B8), size: 19),
                  ),
                  IconButton(
                    visualDensity: VisualDensity.compact,
                    onPressed: () => _deletePost(doc.id),
                    icon: const Icon(Icons.delete_outline,
                        color: Color(0xFF94A3B8), size: 19),
                  ),
                ] else
                  TextButton(
                    style: TextButton.styleFrom(
                      backgroundColor: const Color(0xFF1E293B),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 12, vertical: 4),
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    ),
                    onPressed: () => Navigator.push(
                      context,
                      MaterialPageRoute(
                        builder: (_) => ChatScreen(
                          myUid: widget.user.uid,
                          myName: _myName,
                          peerUid: authorId,
                          peerName: author,
                          peerPhoto: avatar,
                          peerOnline: false,
                        ),
                      ),
                    ),
                    child: const Text('Message',
                        style: TextStyle(
                            color: Color(0xFF60A5FA),
                            fontSize: 12,
                            fontWeight: FontWeight.w700)),
                  ),
              ],
            ),
          ),
          if (text.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
              child: Text(text,
                  style: const TextStyle(
                      color: Color(0xFFE2E8F0), fontSize: 14.5)),
            ),
          if (img.isNotEmpty) smartImage(img, height: 280),
          if (videoUrl.isNotEmpty && img.isEmpty)
            InkWell(
              onTap: () => setState(() => _tab = 1),
              child: Container(
                height: 160,
                width: double.infinity,
                color: const Color(0xFF0B1120),
                child: const Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Icons.play_circle_fill,
                        size: 50, color: Color(0xFF3B82F6)),
                    SizedBox(height: 6),
                    Text('Tap to watch in Reels',
                        style: TextStyle(color: Color(0xFF94A3B8))),
                  ],
                ),
              ),
            ),
          if (likes.isNotEmpty || comments.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 8, 14, 2),
              child: Row(
                children: [
                  if (likes.isNotEmpty) ...[
                    const Icon(Icons.thumb_up_alt_rounded,
                        size: 14, color: Color(0xFFFBBF24)),
                    const SizedBox(width: 5),
                    Text('${likes.length}',
                        style: const TextStyle(
                            color: Color(0xFF94A3B8), fontSize: 12)),
                  ],
                  const Spacer(),
                  if (comments.isNotEmpty)
                    Text('${comments.length} comments',
                        style: const TextStyle(
                            color: Color(0xFF94A3B8), fontSize: 12)),
                ],
              ),
            ),
          const Divider(height: 12, color: Color(0x18FFFFFF)),
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceAround,
              children: [
                TextButton.icon(
                  onPressed: () => _toggleLike(doc.id, likes),
                  icon: Icon(
                    liked ? Icons.thumb_up_rounded : Icons.thumb_up_outlined,
                    color: liked
                        ? const Color(0xFF3B82F6)
                        : const Color(0xFF94A3B8),
                    size: 18,
                  ),
                  label: Text('Like',
                      style: TextStyle(
                          fontSize: 12.5,
                          color: liked
                              ? const Color(0xFF3B82F6)
                              : const Color(0xFF94A3B8))),
                ),
                TextButton.icon(
                  onPressed: () => _openComments(doc.id, comments),
                  icon: const Icon(Icons.mode_comment_outlined,
                      color: Color(0xFF94A3B8), size: 18),
                  label: const Text('Comment',
                      style:
                          TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8))),
                ),
                TextButton.icon(
                  onPressed: () {
                    setState(() {
                      if (isSaved) {
                        _savedIds.remove(doc.id);
                      } else {
                        _savedIds.add(doc.id);
                      }
                    });
                    _toast(isSaved ? 'Removed from saved' : 'Saved!');
                  },
                  icon: Icon(
                    isSaved ? Icons.bookmark : Icons.bookmark_border,
                    color: isSaved
                        ? const Color(0xFF3B82F6)
                        : const Color(0xFF94A3B8),
                    size: 18,
                  ),
                  label: Text('Save',
                      style: TextStyle(
                          fontSize: 12.5,
                          color: isSaved
                              ? const Color(0xFF3B82F6)
                              : const Color(0xFF94A3B8))),
                ),
                TextButton.icon(
                  onPressed: () => _toast('Share link copied!'),
                  icon: const Icon(Icons.share_outlined,
                      color: Color(0xFF94A3B8), size: 18),
                  label: const Text('Share',
                      style:
                          TextStyle(fontSize: 12.5, color: Color(0xFF94A3B8))),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _chatsTab() {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 6, 14, 8),
          child: TextField(
            onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: 'Search',
              prefixIcon: const Icon(Icons.search, color: Color(0xFF94A3B8)),
              filled: true,
              fillColor: const Color(0xFF151C2B),
              contentPadding: const EdgeInsets.symmetric(vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        // Your Note row (BaatCheet v90 style)
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 0, 14, 10),
          child: Row(
            children: [
              InkWell(
                onTap: _openNoteEditor,
                child: Column(
                  children: [
                    if (_myNote.isNotEmpty)
                      Container(
                        margin: const EdgeInsets.only(bottom: 2),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 8, vertical: 2),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(_myNote,
                            style: const TextStyle(fontSize: 10)),
                      ),
                    Stack(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(2.5),
                          decoration: const BoxDecoration(
                            shape: BoxShape.circle,
                            gradient: LinearGradient(
                              colors: [Color(0xFF6366F1), Color(0xFF06B6D4)],
                            ),
                          ),
                          child: userAvatar(_myName, _myPhoto, radius: 24),
                        ),
                        Positioned(
                          right: 0,
                          bottom: 0,
                          child: Container(
                            width: 13,
                            height: 13,
                            decoration: BoxDecoration(
                              color: const Color(0xFF22C55E),
                              shape: BoxShape.circle,
                              border: Border.all(
                                  color: const Color(0xFF060913), width: 2),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 3),
                    const Text('Your note',
                        style:
                            TextStyle(fontSize: 10.5, color: Color(0xFF94A3B8))),
                  ],
                ),
              ),
              const SizedBox(width: 14),
              const Expanded(
                child: Text('Tap your photo to post a quick note',
                    style: TextStyle(color: Color(0xFF94A3B8), fontSize: 12.5)),
              ),
            ],
          ),
        ),
        // 3-segment Capsule: Inbox | Online | Global
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: const Color(0xFF141B29),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: const Color(0xFF243046)),
            ),
            child: Row(
              children: [
                for (final entry in [
                  (0, 'Inbox'),
                  (1, 'Online'),
                  (2, 'Global')
                ])
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(20),
                      onTap: () {
                        if (entry.$1 == 2) {
                          _openGlobalChat();
                        } else {
                          setState(() => _chatFilter = entry.$1);
                        }
                      },
                      child: Container(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(20),
                          gradient: _chatFilter == entry.$1
                              ? const LinearGradient(colors: [
                                  Color(0xFF6366F1),
                                  Color(0xFF06B6D4),
                                ])
                              : null,
                        ),
                        child: Text(
                          entry.$2,
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 13,
                            color: _chatFilter == entry.$1
                                ? Colors.white
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 10),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection('users').snapshots(),
            builder: (context, snap) {
              final allDocs =
                  snap.hasData ? snap.data!.docs : <QueryDocumentSnapshot>[];
              final docs = allDocs.where((doc) {
                if (doc.id == widget.user.uid) return false;
                final d = docMap(doc);
                final online = d['isOnline'] == true;
                if (_chatFilter == 1 && !online) return false;
                if (_search.isNotEmpty) {
                  final name =
                      strVal(d, ['name', 'displayName', 'username', 'email'])
                          .toLowerCase();
                  return name.contains(_search);
                }
                return true;
              }).toList();

              return ListView(
                padding: const EdgeInsets.fromLTRB(12, 0, 12, 100),
                children: [
                  // Pinned Saathi AI card
                  InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: _openSaathiAi,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141B29),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF28354E)),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 48,
                            height: 48,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              gradient: const LinearGradient(colors: [
                                Color(0xFF6366F1),
                                Color(0xFF06B6D4)
                              ]),
                              border: Border.all(
                                  color: const Color(0xFF22D3EE), width: 1.5),
                            ),
                            child: const Icon(Icons.all_inclusive,
                                color: Colors.white, size: 24),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    const Text('Saathi AI',
                                        style: TextStyle(
                                            fontWeight: FontWeight.w700,
                                            fontSize: 15.5)),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF2563EB),
                                        borderRadius: BorderRadius.circular(8),
                                      ),
                                      child: const Text('AI',
                                          style: TextStyle(
                                              fontSize: 10,
                                              fontWeight: FontWeight.w800)),
                                    ),
                                  ],
                                ),
                                const Text(
                                    'Kuch bhi poocho · Instant Hinglish AI',
                                    style: TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 12.5)),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right,
                              color: Color(0x88FFFFFF)),
                        ],
                      ),
                    ),
                  ),
                  // Pinned Global Live Chat card
                  InkWell(
                    borderRadius: BorderRadius.circular(18),
                    onTap: _openGlobalChat,
                    child: Container(
                      margin: const EdgeInsets.only(bottom: 10),
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141B29),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(color: const Color(0xFF28354E)),
                      ),
                      child: const Row(
                        children: [
                          CircleAvatar(
                            radius: 24,
                            backgroundColor: Color(0xFF2563EB),
                            child: Icon(Icons.groups_rounded,
                                color: Colors.white, size: 24),
                          ),
                          SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text('Global Live Chat',
                                    style: TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15.5)),
                                Text('Sabke saath ek saath baat karo',
                                    style: TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 12.5)),
                              ],
                            ),
                          ),
                          Icon(Icons.chevron_right, color: Color(0x88FFFFFF)),
                        ],
                      ),
                    ),
                  ),
                  if (docs.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: Center(
                        child: Text(
                          _chatFilter == 1
                              ? 'Abhi koi aur online nahi hai.'
                              : 'No users found.',
                          style: const TextStyle(color: Color(0xFF94A3B8)),
                        ),
                      ),
                    ),
                  ...docs.map((doc) {
                    final d = docMap(doc);
                    final name = strVal(d,
                        ['name', 'displayName', 'username', 'email'], 'User');
                    final photo = strVal(d, ['photoURL', 'avatar', 'photo']);
                    final online = d['isOnline'] == true;
                    final sub = _lastSeenText(d['lastSeen'], online);
                    return InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => ChatScreen(
                            myUid: widget.user.uid,
                            myName: _myName,
                            peerUid: doc.id,
                            peerName: name,
                            peerPhoto: photo,
                            peerOnline: online,
                          ),
                        ),
                      ),
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: const Color(0xFF141B29),
                          borderRadius: BorderRadius.circular(18),
                          border: Border.all(color: const Color(0xFF232E44)),
                        ),
                        child: Row(
                          children: [
                            Stack(
                              children: [
                                userAvatar(name, photo, radius: 24),
                                if (online)
                                  Positioned(
                                    right: 0,
                                    bottom: 0,
                                    child: Container(
                                      width: 12,
                                      height: 12,
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF22C55E),
                                        shape: BoxShape.circle,
                                        border: Border.all(
                                            color: const Color(0xFF060913),
                                            width: 2),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    children: [
                                      Flexible(
                                        child: Text(name,
                                            maxLines: 1,
                                            overflow: TextOverflow.ellipsis,
                                            style: const TextStyle(
                                                fontWeight: FontWeight.w700,
                                                fontSize: 15.5)),
                                      ),
                                      const SizedBox(width: 4),
                                      const Icon(Icons.verified,
                                          color: Color(0xFF3B82F6), size: 15),
                                    ],
                                  ),
                                  Text(sub,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: const TextStyle(
                                          color: Color(0xFF94A3B8),
                                          fontSize: 12.5)),
                                ],
                              ),
                            ),
                            const Icon(Icons.chevron_right,
                                color: Color(0x88FFFFFF)),
                          ],
                        ),
                      ),
                    );
                  }),
                ],
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _reelsTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .limit(50)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final reels = snap.data!.docs
            .where((d) => strVal(docMap(d), ['videoUrl']).isNotEmpty)
            .toList();
        if (reels.isEmpty) {
          return Center(
            child: Container(
              margin: const EdgeInsets.all(20),
              padding: const EdgeInsets.all(26),
              decoration: glassBox(radius: 24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.movie_creation_outlined,
                      size: 62, color: Color(0xFF3B82F6)),
                  const SizedBox(height: 10),
                  const Text('Talkizy Reels',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  const SizedBox(height: 6),
                  const Text('No video reels found yet.',
                      style: TextStyle(color: Color(0xFF94A3B8))),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: () => _openCreatePost(startVideo: true),
                    icon: const Icon(Icons.videocam_outlined),
                    label: const Text('Upload a Reel'),
                  ),
                ],
              ),
            ),
          );
        }
        return PageView.builder(
          scrollDirection: Axis.vertical,
          itemCount: reels.length,
          itemBuilder: (_, i) {
            final doc = reels[i];
            final d = docMap(doc);
            final aid = strVal(d, ['authorId', 'uid']);
            final author =
                _nameFor(aid, strVal(d, ['authorName', 'name'], 'Creator'));
            final avatar = _photoFor(aid, strVal(d, ['authorPhoto', 'avatar']));
            final caption = strVal(d, ['text', 'caption']);
            final videoUrl = strVal(d, ['videoUrl']);
            final likes =
                d['likes'] is List ? (d['likes'] as List) : <dynamic>[];
            final liked = likes.contains(widget.user.uid);
            return ReelVideoCard(
              videoUrl: videoUrl,
              author: author,
              avatar: avatar,
              caption: caption,
              likeCount: likes.length,
              liked: liked,
              onLike: () => _toggleLike(doc.id, likes),
            );
          },
        );
      },
    );
  }

  void _openEditProfile() {
    final nameCtrl = TextEditingController(text: _myName);
    final bioCtrl = TextEditingController(text: _myBio);
    final handleCtrl = TextEditingController(text: _displayHandle);
    final workCtrl = TextEditingController(text: _myWork);
    final cityCtrl = TextEditingController(text: _myCity);
    bool saving = false;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) => Padding(
          padding: EdgeInsets.fromLTRB(
              18, 18, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text('Edit Profile',
                    style:
                        TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                const SizedBox(height: 12),
                TextField(
                  controller: nameCtrl,
                  decoration: const InputDecoration(labelText: 'Display Name'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: handleCtrl,
                  decoration:
                      const InputDecoration(labelText: 'Username (no @)'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: bioCtrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Bio'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: workCtrl,
                  decoration: const InputDecoration(labelText: 'Work'),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: cityCtrl,
                  decoration: const InputDecoration(labelText: 'Lives in'),
                ),
                const SizedBox(height: 14),
                SizedBox(
                  width: double.infinity,
                  height: 46,
                  child: FilledButton(
                    onPressed: saving
                        ? null
                        : () async {
                            final nm = nameCtrl.text.trim();
                            if (nm.isEmpty) return;
                            setSheet(() => saving = true);
                            try {
                              await FirebaseFirestore.instance
                                  .collection('users')
                                  .doc(widget.user.uid)
                                  .set({
                                'name': nm,
                                'displayName': nm,
                                'username': handleCtrl.text
                                    .trim()
                                    .replaceAll('@', '')
                                    .toLowerCase(),
                                'bio': bioCtrl.text.trim(),
                                'work': workCtrl.text.trim(),
                                'city': cityCtrl.text.trim(),
                              }, SetOptions(merge: true));
                              await widget.user.updateDisplayName(nm);
                              if (ctx.mounted) Navigator.pop(ctx);
                              _toast('Profile updated!');
                            } catch (e) {
                              setSheet(() => saving = false);
                              _toast('Update failed: $e');
                            }
                          },
                    child: Text(saving ? 'Saving...' : 'Save Changes'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Future<void> _updateAvatarPhoto() async {
    try {
      final f = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 80,
        maxWidth: 800,
      );
      if (f == null) return;
      _toast('Uploading photo...');
      final url = await uploadToCloudinary(f, isVideo: false);
      if (url == null || url.isEmpty) {
        _toast('Upload failed. Try again.');
        return;
      }
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.uid)
          .set({'photoURL': url, 'avatar': url}, SetOptions(merge: true));
      await widget.user.updatePhotoURL(url);
      _toast('Profile photo updated!');
    } catch (_) {
      _toast('Could not open gallery.');
    }
  }

  Widget _statCol(String count, String label) {
    return Expanded(
      child: Column(
        children: [
          Text(count,
              style: const TextStyle(
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                  color: Colors.white)),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(fontSize: 11.5, color: Color(0xFF94A3B8))),
        ],
      ),
    );
  }

  Widget _profileTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .limit(80)
          .snapshots(),
      builder: (context, snap) {
        final all = snap.hasData ? snap.data!.docs : <QueryDocumentSnapshot>[];
        final myPosts = all.where((doc) {
          final d = docMap(doc);
          return strVal(d, ['authorId', 'uid']) == widget.user.uid &&
              strVal(d, ['type']) != 'story' &&
              strVal(d, ['videoUrl']).isEmpty;
        }).toList();
        final myReels = all.where((doc) {
          final d = docMap(doc);
          return strVal(d, ['authorId', 'uid']) == widget.user.uid &&
              strVal(d, ['videoUrl']).isNotEmpty;
        }).toList();
        final saved = all.where((doc) {
          final d = docMap(doc);
          final likes = d['likes'] is List ? (d['likes'] as List) : <dynamic>[];
          return likes.contains(widget.user.uid) || _savedIds.contains(doc.id);
        }).toList();
        int totalLikes = 0;
        for (final doc in [...myPosts, ...myReels]) {
          final d = docMap(doc);
          if (d['likes'] is List) totalLikes += (d['likes'] as List).length;
        }

        final activeList = _profileSubTab == 0
            ? myPosts
            : (_profileSubTab == 1 ? myReels : saved);

        return ListView(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 100),
          children: [
            // Centered Hero Profile (BaatCheet v90 style)
            Center(
              child: Stack(
                children: [
                  Container(
                    padding: const EdgeInsets.all(3.5),
                    decoration: const BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: LinearGradient(
                        colors: [Color(0xFFA855F7), Color(0xFF06B6D4)],
                      ),
                    ),
                    child: userAvatar(_myName, _myPhoto, radius: 52),
                  ),
                  Positioned(
                    right: 2,
                    bottom: 2,
                    child: InkWell(
                      onTap: _updateAvatarPhoto,
                      child: Container(
                        width: 30,
                        height: 30,
                        decoration: BoxDecoration(
                          color: const Color(0xFF3B82F6),
                          shape: BoxShape.circle,
                          border: Border.all(
                              color: const Color(0xFF060913), width: 2.5),
                        ),
                        child: const Icon(Icons.add,
                            size: 18, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(_myName,
                    style: const TextStyle(
                        fontSize: 22, fontWeight: FontWeight.w800)),
                const SizedBox(width: 6),
                const Icon(Icons.verified, color: Color(0xFF3B82F6), size: 20),
              ],
            ),
            const SizedBox(height: 2),
            Center(
              child: Text('@$_displayHandle',
                  style:
                      const TextStyle(color: Color(0xFF94A3B8), fontSize: 13.5)),
            ),
            const SizedBox(height: 6),
            Center(
              child: Text(_myBio,
                  textAlign: TextAlign.center,
                  style:
                      const TextStyle(color: Color(0xFFE2E8F0), fontSize: 14)),
            ),
            if (_myWork.isNotEmpty || _myCity.isNotEmpty) ...[
              const SizedBox(height: 6),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  if (_myWork.isNotEmpty) ...[
                    const Icon(Icons.work_outline,
                        size: 14, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 4),
                    Text(_myWork,
                        style: const TextStyle(
                            color: Color(0xFFCBD5E1), fontSize: 12.5)),
                    const SizedBox(width: 12),
                  ],
                  if (_myCity.isNotEmpty) ...[
                    const Icon(Icons.location_on_outlined,
                        size: 14, color: Color(0xFF94A3B8)),
                    const SizedBox(width: 4),
                    Text('Lives in $_myCity',
                        style: const TextStyle(
                            color: Color(0xFFCBD5E1), fontSize: 12.5)),
                  ],
                ],
              ),
            ],
            const SizedBox(height: 16),

            // 3-Column Stats Card with vertical dividers
            Container(
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: const Color(0xFF141B29),
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: const Color(0xFF253047)),
              ),
              child: Row(
                children: [
                  _statCol('${myPosts.length + myReels.length}', 'Posts'),
                  Container(width: 1, height: 32, color: const Color(0x28FFFFFF)),
                  _statCol('$_myFollowers', 'Followers'),
                  Container(width: 1, height: 32, color: const Color(0x28FFFFFF)),
                  _statCol('$_myFollowing', 'Following'),
                ],
              ),
            ),
            const SizedBox(height: 12),

            // Creator Dashboard Card
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => CreatorDashboardScreen(
                    uid: widget.user.uid,
                    userName: _myName,
                  ),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: const Color(0xFF141B29),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF253047)),
                ),
                child: Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: BoxDecoration(
                        color: const Color(0xFF1E293B),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: const Icon(Icons.bar_chart_rounded,
                          color: Colors.white, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('CREATOR DASHBOARD',
                              style: TextStyle(
                                  fontSize: 10.5,
                                  letterSpacing: 0.7,
                                  fontWeight: FontWeight.w700,
                                  color: Color(0xFF94A3B8))),
                          const Text('Your dashboard',
                              style: TextStyle(
                                  fontSize: 15.5, fontWeight: FontWeight.w800)),
                          Text('↗ $totalLikes total likes on your posts',
                              style: const TextStyle(
                                  color: Color(0xFF38BDF8), fontSize: 12)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Color(0x88FFFFFF)),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),

            // Edit Profile | Share Profile glowing buttons
            Row(
              children: [
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: _openEditProfile,
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141B29),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                            color: const Color(0xFF06B6D4), width: 1.5),
                      ),
                      child: const Text('Edit Profile',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13.5)),
                    ),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: InkWell(
                    borderRadius: BorderRadius.circular(24),
                    onTap: () => _toast('Profile link ready: @$_displayHandle'),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 11),
                      decoration: BoxDecoration(
                        color: const Color(0xFF141B29),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: const Color(0xFF2D3952)),
                      ),
                      child: const Text('Share Profile',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 13.5)),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 14),

            // Icon-only 3-Tab bar (Grid | Reels | Saved)
            Container(
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: const Color(0xFF141B29),
                borderRadius: BorderRadius.circular(22),
                border: Border.all(color: const Color(0xFF243046)),
              ),
              child: Row(
                children: [
                  for (final entry in [
                    (0, Icons.grid_view_rounded),
                    (1, Icons.movie_outlined),
                    (2, Icons.bookmark_border_rounded),
                  ])
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(18),
                        onTap: () => setState(() => _profileSubTab = entry.$1),
                        child: Container(
                          padding: const EdgeInsets.symmetric(vertical: 9),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(18),
                            color: _profileSubTab == entry.$1
                                ? const Color(0xFF253047)
                                : Colors.transparent,
                          ),
                          child: Icon(
                            entry.$2,
                            size: 21,
                            color: _profileSubTab == entry.$1
                                ? Colors.white
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),

            if (activeList.isEmpty)
              Container(
                padding: const EdgeInsets.all(22),
                decoration: glassBox(radius: 18),
                child: const Center(
                  child: Text('Nothing here yet.',
                      style: TextStyle(color: Color(0xFF94A3B8))),
                ),
              )
            else
              GridView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: 3,
                  crossAxisSpacing: 6,
                  mainAxisSpacing: 6,
                ),
                itemCount: activeList.length,
                itemBuilder: (_, i) {
                  final d = docMap(activeList[i]);
                  final img = strVal(d, ['image', 'mediaUrl']);
                  final vid = strVal(d, ['videoUrl']);
                  final txt = strVal(d, ['text', 'caption']);
                  return ClipRRect(
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      color: const Color(0xFF1A2233),
                      child: img.isNotEmpty
                          ? smartImage(img, height: 120)
                          : vid.isNotEmpty
                              ? const Center(
                                  child: Icon(Icons.play_circle_fill,
                                      color: Color(0xFF3B82F6), size: 32))
                              : Padding(
                                  padding: const EdgeInsets.all(6),
                                  child: Center(
                                    child: Text(txt,
                                        maxLines: 3,
                                        overflow: TextOverflow.ellipsis,
                                        textAlign: TextAlign.center,
                                        style: const TextStyle(fontSize: 10.5)),
                                  ),
                                ),
                    ),
                  );
                },
              ),
          ],
        );
      },
    );
  }

  Widget _dockIcon(int targetTab, IconData activeIcon, IconData idleIcon) {
    final active = _tab == targetTab;
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(22),
        onTap: () => setState(() => _tab = targetTab),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(
              active ? activeIcon : idleIcon,
              size: 25,
              color: active ? const Color(0xFF3B82F6) : const Color(0xFF94A3B8),
            ),
            const SizedBox(height: 3),
            AnimatedContainer(
              duration: const Duration(milliseconds: 160),
              width: active ? 5 : 0,
              height: active ? 5 : 0,
              decoration: const BoxDecoration(
                color: Color(0xFF3B82F6),
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_homeTab(), _reelsTab(), _chatsTab(), _profileTab()];
    return Scaffold(
      extendBody: true,
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        titleSpacing: 14,
        title: Row(
          children: [
            const Text('Talkizy',
                style: TextStyle(fontWeight: FontWeight.w900, fontSize: 23)),
            const SizedBox(width: 6),
            Container(
              width: 8,
              height: 8,
              decoration: const BoxDecoration(
                color: Color(0xFF3B82F6),
                shape: BoxShape.circle,
              ),
            ),
          ],
        ),
        actions: [
          _circleHeaderBtn(
            Icons.search_rounded,
            () => setState(() {
              _tab = 0;
              _showSearch = !_showSearch;
            }),
          ),
          const SizedBox(width: 8),
          _circleHeaderBtn(
            Icons.chat_bubble_outline_rounded,
            () => setState(() => _tab = 2),
          ),
          const SizedBox(width: 8),
          _circleHeaderBtn(
            Icons.notifications_none_rounded,
            _openMenuSettings,
          ),
          const SizedBox(width: 12),
        ],
      ),
      body: Stack(
        children: [
          pages[_tab],
          if (_tab != 1)
            Positioned(
              right: 14,
              bottom: 84,
              child: GestureDetector(
                onTap: _openSaathiAi,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: const LinearGradient(
                      colors: [Color(0xFF4F46E5), Color(0xFF06B6D4)],
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                    ),
                    border: Border.all(
                        color: const Color(0xFF67E8F9), width: 1.8),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x8806B6D4),
                        blurRadius: 16,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.all_inclusive_rounded,
                      color: Colors.white, size: 26),
                ),
              ),
            ),
        ],
      ),
      bottomNavigationBar: SafeArea(
        child: Container(
          height: 62,
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 10),
          decoration: BoxDecoration(
            color: const Color(0xEB182032),
            borderRadius: BorderRadius.circular(32),
            border: Border.all(color: const Color(0xFF2B354B)),
            boxShadow: const [
              BoxShadow(
                color: Color(0x77000000),
                blurRadius: 20,
                offset: Offset(0, 8),
              ),
            ],
          ),
          child: Row(
            children: [
              _dockIcon(0, Icons.home_rounded, Icons.home_outlined),
              _dockIcon(1, Icons.movie_rounded, Icons.movie_outlined),
              // Center Elevated Glowing '+' Button (BaatCheet v90 signature!)
              InkWell(
                borderRadius: BorderRadius.circular(30),
                onTap: _openCreateChooser,
                child: Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: const Color(0xFF1F2A40),
                    border: Border.all(
                        color: const Color(0xFF22D3EE), width: 2),
                    boxShadow: const [
                      BoxShadow(
                        color: Color(0x6606B6D4),
                        blurRadius: 14,
                        spreadRadius: 1,
                      ),
                    ],
                  ),
                  child: const Icon(Icons.add, color: Colors.white, size: 28),
                ),
              ),
              _dockIcon(2, Icons.groups_rounded, Icons.groups_outlined),
              _dockIcon(
                  3, Icons.account_circle_rounded, Icons.account_circle_outlined),
            ],
          ),
        ),
      ),
    );
  }
}

class CreatorDashboardScreen extends StatelessWidget {
  final String uid;
  final String userName;
  const CreatorDashboardScreen({
    super.key,
    required this.uid,
    required this.userName,
  });

  Widget _metricCard(
      IconData icon, String label, String value, Color accent, String sub) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: const Color(0xFF141B29),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF253047)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: accent, size: 22),
          const SizedBox(height: 10),
          Text(value,
              style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w900,
                  color: Colors.white)),
          const SizedBox(height: 2),
          Text(label,
              style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFFCBD5E1))),
          Text(sub,
              style: const TextStyle(fontSize: 10.5, color: Color(0xFF64748B))),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Creator Dashboard',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(uid)
            .snapshots(),
        builder: (context, userSnap) {
          final ud = userSnap.data?.data() ?? <String, dynamic>{};
          final followers = (ud['followers'] is List)
              ? (ud['followers'] as List).length
              : 0;
          final following = (ud['following'] is List)
              ? (ud['following'] as List).length
              : 0;
          return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
            stream: FirebaseFirestore.instance
                .collection('posts')
                .where('authorId', isEqualTo: uid)
                .snapshots(),
            builder: (context, postSnap) {
              final docs = postSnap.data?.docs ?? [];
              int postsCount = 0;
              int reelsCount = 0;
              int totalLikes = 0;
              int totalComments = 0;
              int totalViews = 0;
              for (final d in docs) {
                final m = d.data();
                final type = (m['type'] ?? '').toString();
                if (type == 'story') continue;
                final video = (m['videoUrl'] ?? '').toString();
                if (video.isNotEmpty || type == 'reel') {
                  reelsCount++;
                } else {
                  postsCount++;
                }
                final likes =
                    (m['likes'] is List) ? (m['likes'] as List).length : 0;
                final comments = (m['comments'] is List)
                    ? (m['comments'] as List).length
                    : 0;
                final views = (m['views'] is num)
                    ? (m['views'] as num).toInt()
                    : (likes * 7 + comments * 4 + 5);
                totalLikes += likes;
                totalComments += comments;
                totalViews += views;
              }
              return ListView(
                padding: const EdgeInsets.all(14),
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF1E1B4B), Color(0xFF0E2A3B)],
                      ),
                      borderRadius: BorderRadius.circular(20),
                      border: Border.all(color: const Color(0xFF334155)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const Text('LAST 30 DAYS OVERVIEW',
                            style: TextStyle(
                                fontSize: 10.5,
                                letterSpacing: 0.9,
                                fontWeight: FontWeight.w800,
                                color: Color(0xFF38BDF8))),
                        const SizedBox(height: 6),
                        Text(userName.isEmpty ? 'Creator' : userName,
                            style: const TextStyle(
                                fontSize: 20,
                                fontWeight: FontWeight.w900,
                                color: Colors.white)),
                        const SizedBox(height: 4),
                        Text('↗ $totalViews total reach & views',
                            style: const TextStyle(
                                color: Color(0xFF4ADE80),
                                fontSize: 13,
                                fontWeight: FontWeight.w700)),
                      ],
                    ),
                  ),
                  const SizedBox(height: 14),
                  GridView.count(
                    crossAxisCount: 2,
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    mainAxisSpacing: 10,
                    crossAxisSpacing: 10,
                    childAspectRatio: 1.25,
                    children: [
                      _metricCard(Icons.visibility_rounded, 'Total Views',
                          '$totalViews', const Color(0xFF38BDF8), 'Posts + Reels'),
                      _metricCard(Icons.thumb_up_rounded, 'Total Likes',
                          '$totalLikes', const Color(0xFF4ADE80), 'All content'),
                      _metricCard(Icons.comment_rounded, 'Comments',
                          '$totalComments', const Color(0xFFA78BFA), 'Engagement'),
                      _metricCard(Icons.people_rounded, 'Followers',
                          '$followers', const Color(0xFFF472B6), '$following following'),
                      _metricCard(Icons.grid_view_rounded, 'Posts',
                          '$postsCount', const Color(0xFF60A5FA), 'Feed posts'),
                      _metricCard(Icons.movie_rounded, 'Reels',
                          '$reelsCount', const Color(0xFFFB7185), 'Short videos'),
                    ],
                  ),
                ],
              );
            },
          );
        },
      ),
    );
  }
}

class MenuSettingsScreen extends StatefulWidget {
  final String uid;
  final String userName;
  final VoidCallback onOpenChats;
  final VoidCallback onOpenReels;
  final VoidCallback onOpenSaved;
  final VoidCallback onOpenStory;
  final VoidCallback onOpenReel;
  final VoidCallback onOpenEditProfile;
  final VoidCallback onOpenSaathi;
  final VoidCallback onOpenPrivacy;

  const MenuSettingsScreen({
    super.key,
    required this.uid,
    required this.userName,
    required this.onOpenChats,
    required this.onOpenReels,
    required this.onOpenSaved,
    required this.onOpenStory,
    required this.onOpenReel,
    required this.onOpenEditProfile,
    required this.onOpenSaathi,
    required this.onOpenPrivacy,
  });

  @override
  State<MenuSettingsScreen> createState() => _MenuSettingsScreenState();
}

class _MenuSettingsScreenState extends State<MenuSettingsScreen> {
  bool _showMore = false;
  bool _helpOpen = false;
  bool _settingsOpen = true;
  bool _hideOnline = false;
  bool _hideReceipts = false;
  String _language = 'English';
  String _notifLabel = 'Enabled';
  int _blockedCount = 0;

  @override
  void initState() {
    super.initState();
    _loadPrefs();
  }

  Future<void> _loadPrefs() async {
    try {
      final doc = await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.uid)
          .get();
      final d = doc.data() ?? <String, dynamic>{};
      if (!mounted) return;
      setState(() {
        _hideOnline = d['hideOnline'] == true;
        _hideReceipts = d['hideReceipts'] == true;
        _language = (d['language'] ?? 'English').toString();
        _blockedCount = (d['blockedUsers'] is List)
            ? (d['blockedUsers'] as List).length
            : 0;
      });
    } catch (_) {}
  }

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  Widget _gridCard(IconData icon, String title, Color color, VoidCallback onTap,
      {String? badge}) {
    return Expanded(
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 15),
          decoration: BoxDecoration(
            color: const Color(0xFF141B29),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFF253047)),
          ),
          child: Row(
            children: [
              Icon(icon, color: color, size: 22),
              const SizedBox(width: 10),
              Expanded(
                child: Text(title,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13.5,
                        color: Colors.white)),
              ),
              if (badge != null)
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Text(badge,
                      style: const TextStyle(
                          fontSize: 9,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _catTitle(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(4, 10, 4, 6),
        child: Text(
          t.toUpperCase(),
          style: const TextStyle(
              fontSize: 11,
              letterSpacing: 0.9,
              fontWeight: FontWeight.w800,
              color: Color(0xFF94A3B8)),
        ),
      );

  Widget _setRow(IconData icon, Color iconColor, String title, Widget trailing,
      VoidCallback onTap) {
    return InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        child: Row(
          children: [
            Icon(icon, color: iconColor, size: 21),
            const SizedBox(width: 12),
            Expanded(
              child: Text(title,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: Colors.white)),
            ),
            trailing,
          ],
        ),
      ),
    );
  }

  Widget _divider() =>
      const Divider(height: 1, indent: 46, color: Color(0xFF1F2937));

  Widget _groupCard(List<Widget> children) => Container(
        decoration: BoxDecoration(
          color: const Color(0xFF141B29),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: const Color(0xFF253047)),
        ),
        child: Column(children: children),
      );

  Future<void> _openFeedbackDialog() async {
    final c = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Report a Bug / Feedback'),
        content: TextField(
          controller: c,
          maxLines: 4,
          decoration: const InputDecoration(
            hintText: 'Write your bug report or suggestion...',
            border: OutlineInputBorder(),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Submit')),
        ],
      ),
    );
    final msg = c.text.trim();
    if (ok == true && msg.isNotEmpty) {
      await FirebaseFirestore.instance.collection('feedback').add({
        'uid': widget.uid,
        'userName': widget.userName,
        'text': msg,
        'app': 'Talkizy',
        'createdAt': FieldValue.serverTimestamp(),
      });
      _toast('Feedback sent! Thank you.');
    }
  }

  Future<void> _openBlockedUsers() async {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (ctx) => StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(widget.uid)
            .snapshots(),
        builder: (ctx, snap) {
          final raw = snap.data?.data()?['blockedUsers'];
          final List blocked = raw is List ? List.from(raw) : [];
          return Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Blocked Users (${blocked.length})',
                    style: const TextStyle(
                        fontSize: 17, fontWeight: FontWeight.w800)),
                const SizedBox(height: 12),
                if (blocked.isEmpty)
                  const Padding(
                    padding: EdgeInsets.symmetric(vertical: 20),
                    child: Center(
                      child: Text('No blocked users.',
                          style: TextStyle(color: Color(0xFF94A3B8))),
                    ),
                  )
                else
                  ...blocked.map((b) => ListTile(
                        leading: const Icon(Icons.block, color: Colors.redAccent),
                        title: Text(b.toString()),
                        trailing: TextButton(
                          onPressed: () async {
                            await FirebaseFirestore.instance
                                .collection('users')
                                .doc(widget.uid)
                                .set({
                              'blockedUsers': FieldValue.arrayRemove([b])
                            }, SetOptions(merge: true));
                            if (mounted) {
                              setState(() => _blockedCount =
                                  (_blockedCount - 1).clamp(0, 999));
                            }
                          },
                          child: const Text('Unblock'),
                        ),
                      )),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _sendPasswordReset() async {
    final email = FirebaseAuth.instance.currentUser?.email ?? '';
    if (email.isEmpty) {
      _toast('No email linked to this account.');
      return;
    }
    try {
      await FirebaseAuth.instance.sendPasswordResetEmail(email: email);
      _toast('Password reset link sent to $email');
    } catch (e) {
      _toast('Error: $e');
    }
  }

  Future<void> _confirmDeleteAccount() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete Account?'),
        content: const Text(
            'This will permanently delete your Talkizy login account. This cannot be undone.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel')),
          FilledButton(
              style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete')),
        ],
      ),
    );
    if (ok == true) {
      try {
        await FirebaseAuth.instance.currentUser?.delete();
        if (mounted) Navigator.of(context).popUntil((r) => r.isFirst);
      } catch (e) {
        _toast('Please log out & log in again before deleting. ($e)');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = talkizyThemeMode.value == ThemeMode.dark;
    return Scaffold(
      backgroundColor: const Color(0xFF060913),
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Menu & Settings',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: ListView(
        padding: const EdgeInsets.all(14),
        children: [
          // 2-Column Quick Action Grid (BaatCheet v90 style)
          Row(
            children: [
              _gridCard(Icons.chat_bubble_outline_rounded, 'Messages',
                  const Color(0xFF38BDF8), () {
                Navigator.pop(context);
                widget.onOpenChats();
              }),
              const SizedBox(width: 10),
              _gridCard(Icons.groups_outlined, 'Friends',
                  const Color(0xFF818CF8), () {
                Navigator.pop(context);
                widget.onOpenChats();
              }),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _gridCard(Icons.bar_chart_rounded, 'Creator\nDashboard',
                  const Color(0xFF4ADE80), () {
                Navigator.push(
                  context,
                  MaterialPageRoute(
                    builder: (_) => CreatorDashboardScreen(
                      uid: widget.uid,
                      userName: widget.userName,
                    ),
                  ),
                );
              }, badge: 'NEW'),
              const SizedBox(width: 10),
              _gridCard(Icons.bookmark_border_rounded, 'Saved',
                  const Color(0xFFF472B6), () {
                Navigator.pop(context);
                widget.onOpenSaved();
              }),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _gridCard(Icons.call_outlined, 'Call History',
                  const Color(0xFF2DD4BF),
                  () => _toast('Audio/Video calling coming in next package batch')),
              const SizedBox(width: 10),
              _gridCard(Icons.add_photo_alternate_outlined, 'Add Story',
                  const Color(0xFFA78BFA), () {
                Navigator.pop(context);
                widget.onOpenStory();
              }),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _gridCard(Icons.movie_creation_outlined, 'Upload Reel',
                  const Color(0xFFFB7185), () {
                Navigator.pop(context);
                widget.onOpenReel();
              }),
              const SizedBox(width: 10),
              _gridCard(Icons.auto_awesome_rounded, 'Saathi AI',
                  const Color(0xFF38BDF8), () {
                Navigator.pop(context);
                widget.onOpenSaathi();
              }),
            ],
          ),

          // See more extra shortcuts
          if (_showMore) ...[
            const SizedBox(height: 10),
            Row(
              children: [
                _gridCard(Icons.manage_accounts_outlined, 'Edit Profile',
                    const Color(0xFF38BDF8), () {
                  Navigator.pop(context);
                  widget.onOpenEditProfile();
                }),
                const SizedBox(width: 10),
                _gridCard(Icons.video_library_outlined, 'Reels',
                    const Color(0xFFFB7185), () {
                  Navigator.pop(context);
                  widget.onOpenReels();
                }),
              ],
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                _gridCard(Icons.group_add_outlined, 'Create Group',
                    const Color(0xFF34D399), () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => CreateGroupScreen(
                        myUid: widget.uid,
                        myName: widget.userName,
                      ),
                    ),
                  );
                }),
                const SizedBox(width: 10),
                _gridCard(Icons.notifications_active_outlined, 'Alerts Feed',
                    const Color(0xFFFBBF24), () {
                  Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => NotificationsScreen(myUid: widget.uid),
                    ),
                  );
                }),
              ],
            ),
            const SizedBox(height: 10),
            InkWell(
              borderRadius: BorderRadius.circular(18),
              onTap: () => _toast(
                  'Invite link copied! Share Talkizy with friends.'),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                decoration: BoxDecoration(
                  color: const Color(0xFF141B29),
                  borderRadius: BorderRadius.circular(18),
                  border: Border.all(color: const Color(0xFF253047)),
                ),
                child: const Row(
                  children: [
                    Icon(Icons.share_rounded, color: Color(0xFF34D399)),
                    SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text('Invite Friends on WhatsApp',
                              style: TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 13.5,
                                  color: Colors.white)),
                          Text('Pehle 100 members ko free Blue Tick!',
                              style: TextStyle(
                                  fontSize: 11, color: Color(0xFF34D399))),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],

          const SizedBox(height: 10),
          Center(
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: () => setState(() => _showMore = !_showMore),
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 20, vertical: 7),
                decoration: BoxDecoration(
                  color: const Color(0xFF141B29),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: const Color(0xFF253047)),
                ),
                child: Text(_showMore ? 'See less ⌃' : 'See more ⌄',
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Colors.white)),
              ),
            ),
          ),

          const SizedBox(height: 14),

          // Expandable Accordion: Help and support
          _groupCard([
            InkWell(
              onTap: () => setState(() => _helpOpen = !_helpOpen),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Row(
                  children: [
                    const Icon(Icons.help_outline_rounded,
                        color: Colors.white, size: 22),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text('Help and support',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                    ),
                    Icon(
                      _helpOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: const Color(0xFF94A3B8),
                    ),
                  ],
                ),
              ),
            ),
            if (_helpOpen) ...[
              _divider(),
              _setRow(
                Icons.bug_report_outlined,
                const Color(0xFFF59E0B),
                'Report a Bug / Feedback',
                const Icon(Icons.chevron_right, color: Color(0xFF94A3B8)),
                _openFeedbackDialog,
              ),
              _divider(),
              _setRow(
                Icons.system_update_rounded,
                const Color(0xFF22D3EE),
                'Check for Update',
                const Text('v$kAppVersionName',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF22D3EE))),
                () async {
                  try {
                    final doc = await FirebaseFirestore.instance
                        .collection('app_config')
                        .doc('latest')
                        .get();
                    final d = doc.data() ?? <String, dynamic>{};
                    final lc = d['versionCode'] is num
                        ? (d['versionCode'] as num).toInt()
                        : 0;
                    if (lc > kAppVersionCode) {
                      final url =
                          (d['apkUrl'] ?? kDefaultApkUrl).toString().trim();
                      Clipboard.setData(ClipboardData(text: url));
                      _toast(
                          'New v${d['versionName'] ?? 'update'} available! Link copied.');
                    } else {
                      _toast('You are on latest Talkizy v$kAppVersionName!');
                    }
                  } catch (_) {
                    _toast('You are on Talkizy v$kAppVersionName');
                  }
                },
              ),
            ],
          ]),

          const SizedBox(height: 12),

          // Expandable Accordion: Settings and privacy
          _groupCard([
            InkWell(
              onTap: () => setState(() => _settingsOpen = !_settingsOpen),
              child: Padding(
                padding:
                    const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
                child: Row(
                  children: [
                    const Icon(Icons.settings_outlined,
                        color: Colors.white, size: 22),
                    const SizedBox(width: 12),
                    const Expanded(
                      child: Text('Settings and privacy',
                          style: TextStyle(
                              fontSize: 15,
                              fontWeight: FontWeight.w800,
                              color: Colors.white)),
                    ),
                    Icon(
                      _settingsOpen
                          ? Icons.keyboard_arrow_up_rounded
                          : Icons.keyboard_arrow_down_rounded,
                      color: const Color(0xFF94A3B8),
                    ),
                  ],
                ),
              ),
            ),
          ]),

          if (_settingsOpen) ...[
            // APPEARANCE & SOUNDS
            _catTitle('Appearance & Sounds'),
            _groupCard([
              _setRow(
                isDark ? Icons.dark_mode_rounded : Icons.light_mode_rounded,
                const Color(0xFFA78BFA),
                'Dark Mode',
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  decoration: BoxDecoration(
                    gradient: const LinearGradient(
                        colors: [Color(0xFF8B5CF6), Color(0xFF06B6D4)]),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(isDark ? 'ON' : 'OFF',
                      style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w800,
                          color: Colors.white)),
                ),
                () {
                  setState(() {
                    talkizyThemeMode.value =
                        isDark ? ThemeMode.light : ThemeMode.dark;
                  });
                },
              ),
              _divider(),
              _setRow(
                talkizyAlertSound
                    ? Icons.volume_up_rounded
                    : Icons.volume_off_rounded,
                const Color(0xFF38BDF8),
                'Alert Sound',
                Text(talkizyAlertSound ? 'ON' : 'OFF',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: talkizyAlertSound
                            ? const Color(0xFF38BDF8)
                            : const Color(0xFF94A3B8))),
                () => setState(() => talkizyAlertSound = !talkizyAlertSound),
              ),
              _divider(),
              _setRow(
                Icons.notifications_none_rounded,
                const Color(0xFF818CF8),
                'Notifications',
                Text(_notifLabel,
                    style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                        color: Color(0xFF10B981))),
                () async {
                  final s = await FirebaseMessaging.instance.requestPermission();
                  setState(() => _notifLabel =
                      s.authorizationStatus == AuthorizationStatus.authorized
                          ? 'Enabled'
                          : 'Blocked');
                  _toast('Notification status: $_notifLabel');
                },
              ),
              _divider(),
              _setRow(
                Icons.send_rounded,
                const Color(0xFF34D399),
                'Test Notification',
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: const Color(0xFF10B981).withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: const Text('Tap to test',
                      style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF34D399))),
                ),
                () async {
                  final res =
                      await PushService.sendTestNotification(widget.uid);
                  _toast(res);
                },
              ),
            ]),

            // PRIVACY & PREFERENCES
            _catTitle('Privacy & Preferences'),
            _groupCard([
              _setRow(
                Icons.visibility_outlined,
                const Color(0xFF34D399),
                'Online Status / Last Seen',
                Text(_hideOnline ? 'Hidden' : 'Visible',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _hideOnline
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF34D399))),
                () async {
                  setState(() => _hideOnline = !_hideOnline);
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(widget.uid)
                      .set({'hideOnline': _hideOnline},
                          SetOptions(merge: true));
                },
              ),
              _divider(),
              _setRow(
                Icons.done_all_rounded,
                const Color(0xFF38BDF8),
                'Read Receipts (Blue Tick)',
                Text(_hideReceipts ? 'OFF' : 'ON',
                    style: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        color: _hideReceipts
                            ? const Color(0xFF94A3B8)
                            : const Color(0xFF38BDF8))),
                () async {
                  setState(() => _hideReceipts = !_hideReceipts);
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(widget.uid)
                      .set({'hideReceipts': _hideReceipts},
                          SetOptions(merge: true));
                },
              ),
              _divider(),
              _setRow(
                Icons.language_rounded,
                const Color(0xFFA78BFA),
                'App Language',
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(_language,
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF94A3B8))),
                    const Icon(Icons.chevron_right,
                        size: 18, color: Color(0xFF94A3B8)),
                  ],
                ),
                () async {
                  const langs = ['English', 'Hinglish', 'Hindi', 'Bengali'];
                  final next =
                      langs[(langs.indexOf(_language) + 1) % langs.length];
                  setState(() => _language = next);
                  await FirebaseFirestore.instance
                      .collection('users')
                      .doc(widget.uid)
                      .set({'language': next}, SetOptions(merge: true));
                  _toast('Language set to $next');
                },
              ),
            ]),

            // SECURITY & ACCOUNT
            _catTitle('Security & Account'),
            _groupCard([
              _setRow(
                Icons.key_rounded,
                const Color(0xFF818CF8),
                'Change / Reset Password',
                const Icon(Icons.chevron_right, color: Color(0xFF94A3B8)),
                _sendPasswordReset,
              ),
              _divider(),
              _setRow(
                Icons.shield_outlined,
                const Color(0xFF38BDF8),
                'Blocked Users',
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('$_blockedCount',
                        style: const TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFF94A3B8))),
                    const Icon(Icons.chevron_right,
                        size: 18, color: Color(0xFF94A3B8)),
                  ],
                ),
                _openBlockedUsers,
              ),
              _divider(),
              _setRow(
                Icons.refresh_rounded,
                const Color(0xFF60A5FA),
                'Clear Cache & Refresh',
                const Icon(Icons.chevron_right, color: Color(0xFF94A3B8)),
                () {
                  PaintingBinding.instance.imageCache.clear();
                  PaintingBinding.instance.imageCache.clearLiveImages();
                  _toast('Cache cleared!');
                },
              ),
              _divider(),
              _setRow(
                Icons.privacy_tip_outlined,
                const Color(0xFF94A3B8),
                'Privacy, Terms & Guidelines',
                const Icon(Icons.chevron_right, color: Color(0xFF94A3B8)),
                widget.onOpenPrivacy,
              ),
              _divider(),
              _setRow(
                Icons.delete_forever_outlined,
                Colors.redAccent,
                'Delete Account',
                const Icon(Icons.chevron_right, color: Colors.redAccent),
                _confirmDeleteAccount,
              ),
            ]),
          ],

          const SizedBox(height: 14),
          Container(
            decoration: BoxDecoration(
              color: const Color(0xFF24131A),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: Colors.redAccent.withValues(alpha: 0.4)),
            ),
            child: ListTile(
              leading:
                  const Icon(Icons.logout_rounded, color: Colors.redAccent),
              title: const Text('Logout',
                  style: TextStyle(
                      color: Colors.redAccent, fontWeight: FontWeight.w700)),
              onTap: () async {
                Navigator.of(context).popUntil((r) => r.isFirst);
                await FirebaseAuth.instance.signOut();
              },
            ),
          ),
          const SizedBox(height: 24),
        ],
      ),
    );
  }
}

class GlobalChatScreen extends StatefulWidget {
  final String myUid;
  final String myName;
  const GlobalChatScreen({
    super.key,
    required this.myUid,
    required this.myName,
  });

  @override
  State<GlobalChatScreen> createState() => _GlobalChatScreenState();
}

class _GlobalChatScreenState extends State<GlobalChatScreen> {
  final _ctrl = TextEditingController();

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    try {
      await FirebaseFirestore.instance.collection('messages').add({
        'authorId': widget.myUid,
        'authorName': widget.myName,
        'text': text,
        'createdAt': FieldValue.serverTimestamp(),
        'clientTs': DateTime.now().millisecondsSinceEpoch,
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Send failed: $e')));
      }
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Global Live Chat'),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('messages')
                  .orderBy('createdAt', descending: true)
                  .limit(100)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final msgs = snap.data!.docs.where((d) {
                  return strVal(docMap(d), ['text', 'message']).isNotEmpty;
                }).toList();
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: msgs.length,
                  itemBuilder: (_, i) {
                    final d = docMap(msgs[i]);
                    final me =
                        strVal(d, ['authorId', 'senderId']) == widget.myUid;
                    final author = strVal(d, ['authorName', 'name'], 'User');
                    final txt = strVal(d, ['text', 'message']);
                    return Align(
                      alignment:
                          me ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        constraints: const BoxConstraints(maxWidth: 280),
                        decoration: BoxDecoration(
                          color: me
                              ? const Color(0xFF2563EB)
                              : const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!me)
                              Text(author,
                                  style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF38BDF8))),
                            Text(txt,
                                style: const TextStyle(color: Colors.white)),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Message everyone...',
                        filled: true,
                        fillColor: const Color(0x14FFFFFF),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _send,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ReelVideoCard extends StatefulWidget {
  final String videoUrl;
  final String author;
  final String avatar;
  final String caption;
  final int likeCount;
  final bool liked;
  final VoidCallback onLike;

  const ReelVideoCard({
    super.key,
    required this.videoUrl,
    required this.author,
    required this.avatar,
    required this.caption,
    required this.likeCount,
    required this.liked,
    required this.onLike,
  });

  @override
  State<ReelVideoCard> createState() => _ReelVideoCardState();
}

class _ReelVideoCardState extends State<ReelVideoCard> {
  VideoPlayerController? _ctrl;
  bool _ready = false;
  bool _failed = false;
  bool _muted = false;

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      final c = VideoPlayerController.networkUrl(Uri.parse(widget.videoUrl));
      _ctrl = c;
      await c.initialize();
      await c.setLooping(true);
      await c.play();
      if (mounted) setState(() => _ready = true);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  @override
  void dispose() {
    _ctrl?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final c = _ctrl;
    return GestureDetector(
      onTap: () {
        if (c == null || !_ready) return;
        setState(() {
          if (c.value.isPlaying) {
            c.pause();
          } else {
            c.play();
          }
        });
      },
      child: Container(
        margin: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(24),
          color: const Color(0xFF0B1120),
          border: Border.all(color: const Color(0x26FFFFFF)),
        ),
        clipBehavior: Clip.antiAlias,
        child: Stack(
          fit: StackFit.expand,
          children: [
            if (_ready && c != null)
              FittedBox(
                fit: BoxFit.cover,
                child: SizedBox(
                  width: c.value.size.width,
                  height: c.value.size.height,
                  child: VideoPlayer(c),
                ),
              )
            else if (_failed)
              const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.error_outline,
                        size: 46, color: Color(0xFF94A3B8)),
                    SizedBox(height: 8),
                    Text('Video unavailable',
                        style: TextStyle(color: Color(0xFF94A3B8))),
                  ],
                ),
              )
            else
              const Center(child: CircularProgressIndicator()),
            if (_ready && c != null && !c.value.isPlaying)
              const Center(
                child: Icon(Icons.play_arrow_rounded,
                    size: 72, color: Colors.white70),
              ),
            Positioned(
              top: 14,
              right: 14,
              child: IconButton.filledTonal(
                onPressed: () {
                  if (c == null || !_ready) return;
                  setState(() {
                    _muted = !_muted;
                    c.setVolume(_muted ? 0 : 1);
                  });
                },
                icon: Icon(_muted ? Icons.volume_off : Icons.volume_up),
              ),
            ),
            Positioned(
              left: 0,
              right: 0,
              bottom: 0,
              child: Container(
                padding: const EdgeInsets.fromLTRB(16, 42, 16, 18),
                decoration: const BoxDecoration(
                  gradient: LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [Colors.transparent, Colors.black87],
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        userAvatar(widget.author, widget.avatar, radius: 16),
                        const SizedBox(width: 8),
                        Text('@${widget.author}',
                            style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.bold,
                                color: Colors.white)),
                      ],
                    ),
                    if (widget.caption.isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Text(widget.caption,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                              color: Color(0xFFE2E8F0), fontSize: 13.5)),
                    ],
                    const SizedBox(height: 8),
                    InkWell(
                      onTap: widget.onLike,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            widget.liked
                                ? Icons.favorite
                                : Icons.favorite_border,
                            color: widget.liked
                                ? Colors.pinkAccent
                                : Colors.white,
                            size: 20,
                          ),
                          const SizedBox(width: 6),
                          Text('${widget.likeCount} likes',
                              style: const TextStyle(color: Colors.white)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class SaathiAiScreen extends StatefulWidget {
  const SaathiAiScreen({super.key});

  @override
  State<SaathiAiScreen> createState() => _SaathiAiScreenState();
}

class _SaathiAiScreenState extends State<SaathiAiScreen> {
  final _ctrl = TextEditingController();
  final _messages = <Map<String, String>>[
    {
      'role': 'assistant',
      'text':
          'Namaste! Main Saathi AI hu. Kuch bhi poocho — Hinglish, Hindi, Bengali ya English me.',
    },
  ];
  bool _loading = false;

  Future<void> _send([String? preset]) async {
    final text = (preset ?? _ctrl.text).trim();
    if (text.isEmpty || _loading) return;
    _ctrl.clear();
    setState(() {
      _messages.add({'role': 'user', 'text': text});
      _loading = true;
    });
    try {
      final res = await http
          .post(
            Uri.parse(kSaathiAiUrl),
            headers: {'Content-Type': 'application/json'},
            body: jsonEncode({'messages': _messages}),
          )
          .timeout(const Duration(seconds: 25));
      final data = jsonDecode(res.body);
      final reply = (data is Map && data['reply'] != null)
          ? data['reply'].toString()
          : (data is Map && data['error'] != null)
              ? 'Error: ${data['error']}'
              : 'Sorry, reply nahi mila.';
      if (mounted) {
        setState(() => _messages.add({'role': 'assistant', 'text': reply}));
      }
    } catch (_) {
      if (mounted) {
        setState(() => _messages.add({
              'role': 'assistant',
              'text': 'Network busy hai, thodi der baad try karo.',
            }));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  void dispose() {
    _ctrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Row(
          children: [
            CircleAvatar(
              radius: 16,
              backgroundColor: Color(0xFF4F46E5),
              child: Icon(Icons.auto_awesome, color: Colors.white, size: 18),
            ),
            SizedBox(width: 10),
            Text('Saathi AI'),
          ],
        ),
      ),
      body: Column(
        children: [
          if (_messages.length <= 1)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Row(
                children: [
                  for (final q in [
                    'Ek mast Hindi joke sunao',
                    'Aaj kya khana banau?',
                    'English me short leave email likho'
                  ])
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ActionChip(
                        label: Text(q),
                        onPressed: () => _send(q),
                      ),
                    ),
                ],
              ),
            ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.all(12),
              itemCount: _messages.length + (_loading ? 1 : 0),
              itemBuilder: (_, i) {
                if (i == _messages.length) {
                  return const Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: EdgeInsets.all(10),
                      child: Text('Saathi AI soch raha hai...',
                          style: TextStyle(color: Color(0xFF94A3B8))),
                    ),
                  );
                }
                final m = _messages[i];
                final me = m['role'] == 'user';
                return Align(
                  alignment: me ? Alignment.centerRight : Alignment.centerLeft,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 10),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 14, vertical: 10),
                    constraints: const BoxConstraints(maxWidth: 290),
                    decoration: BoxDecoration(
                      color: me
                          ? const Color(0xFF4F46E5)
                          : const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(18),
                    ),
                    child: Text(m['text'] ?? '',
                        style: const TextStyle(color: Colors.white)),
                  ),
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Ask Saathi AI...',
                        filled: true,
                        fillColor: const Color(0x14FFFFFF),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 16, vertical: 10),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _loading ? null : () => _send(),
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ChatScreen extends StatefulWidget {
  final String myUid;
  final String myName;
  final String peerUid;
  final String peerName;
  final String peerPhoto;
  final bool peerOnline;

  const ChatScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.peerUid,
    required this.peerName,
    required this.peerPhoto,
    required this.peerOnline,
  });

  @override
  State<ChatScreen> createState() => _ChatScreenState();
}

class _ChatScreenState extends State<ChatScreen> {
  final _msg = TextEditingController();
  final _picker = ImagePicker();
  bool _uploading = false;
  late final String _roomId;
  String? _replyText;
  String? _replyAuthor;
  Timer? _typingTimer;
  int _wallpaperIdx = 0;

  static const List<List<Color>> _wallpapers = [
    [Color(0xFF060913), Color(0xFF060913)], // Default Dark
    [Color(0xFF071326), Color(0xFF0B2545)], // Midnight Blue
    [Color(0xFF150B29), Color(0xFF2B1055)], // Violet Glow
    [Color(0xFF051C16), Color(0xFF064E3B)], // Emerald Dark
    [Color(0xFF1F0A14), Color(0xFF4C0519)], // Rose Night
  ];
  static const List<String> _wallpaperNames = [
    'Default Dark',
    'Midnight Blue',
    'Violet Glow',
    'Emerald Dark',
    'Rose Night',
  ];

  @override
  void initState() {
    super.initState();
    _roomId = dmRoomId(widget.myUid, widget.peerUid);
  }

  @override
  void dispose() {
    _typingTimer?.cancel();
    _setTyping(false);
    _msg.dispose();
    super.dispose();
  }

  String formatClock(int ms) {
    if (ms <= 0) return '';
    final dt = DateTime.fromMillisecondsSinceEpoch(ms);
    final h24 = dt.hour;
    final ampm = h24 >= 12 ? 'PM' : 'AM';
    final h = h24 % 12 == 0 ? 12 : h24 % 12;
    final m = dt.minute.toString().padLeft(2, '0');
    return '$h:$m $ampm';
  }

  void _setTyping(bool active) {
    FirebaseFirestore.instance.collection('dms').doc(_roomId).set({
      'typing_${widget.myUid}': active
          ? DateTime.now().millisecondsSinceEpoch
          : 0,
    }, SetOptions(merge: true)).catchError((_) {});
  }

  void _onInputChanged(String v) {
    _setTyping(v.trim().isNotEmpty);
    _typingTimer?.cancel();
    _typingTimer = Timer(const Duration(seconds: 3), () => _setTyping(false));
  }

  Future<void> _sendText() async {
    final text = _msg.text.trim();
    if (text.isEmpty) return;
    final replyTxt = _replyText;
    final replyAuth = _replyAuthor;
    _msg.clear();
    setState(() {
      _replyText = null;
      _replyAuthor = null;
    });
    _setTyping(false);
    try {
      final roomRef = FirebaseFirestore.instance.collection('dms').doc(_roomId);
      await roomRef.collection('messages').add({
        'authorId': widget.myUid,
        'authorName': widget.myName,
        'text': text,
        'image': '',
        if (replyTxt != null && replyTxt.isNotEmpty) 'replyText': replyTxt,
        if (replyAuth != null && replyAuth.isNotEmpty) 'replyAuthor': replyAuth,
        'createdAt': FieldValue.serverTimestamp(),
        'clientTs': DateTime.now().millisecondsSinceEpoch,
      });
      roomRef.set({
        'lastRead_${widget.myUid}': DateTime.now().millisecondsSinceEpoch,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).catchError((_) {});
      PushService.notifyPeer(
        peerUid: widget.peerUid,
        title: widget.myName,
        body: text,
      );
    } catch (e) {
      if (mounted) {
        _msg.text = text;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Send failed: $e')),
        );
      }
    }
  }

  Future<void> _sendImage() async {
    if (_uploading) return;
    try {
      final f = await _picker.pickImage(
        source: ImageSource.gallery,
        imageQuality: 78,
        maxWidth: 1280,
      );
      if (f == null) return;
      setState(() => _uploading = true);
      final url = await uploadToCloudinary(f, isVideo: false);
      if (url == null || url.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Photo upload failed. Try again.')),
          );
        }
        return;
      }
      final roomRef = FirebaseFirestore.instance.collection('dms').doc(_roomId);
      await roomRef.collection('messages').add({
        'authorId': widget.myUid,
        'authorName': widget.myName,
        'text': '',
        'image': url,
        'createdAt': FieldValue.serverTimestamp(),
        'clientTs': DateTime.now().millisecondsSinceEpoch,
      });
      roomRef.set({
        'lastRead_${widget.myUid}': DateTime.now().millisecondsSinceEpoch,
        'updatedAt': FieldValue.serverTimestamp(),
      }, SetOptions(merge: true)).catchError((_) {});
      PushService.notifyPeer(
        peerUid: widget.peerUid,
        title: widget.myName,
        body: 'Sent a photo',
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Photo send failed: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  void _openWallpaperPicker() {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Chat Wallpaper',
                style: TextStyle(fontSize: 17, fontWeight: FontWeight.w800)),
            const SizedBox(height: 12),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: List.generate(_wallpapers.length, (i) {
                return InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: () {
                    setState(() => _wallpaperIdx = i);
                    FirebaseFirestore.instance
                        .collection('dms')
                        .doc(_roomId)
                        .set({'wallpaper': i}, SetOptions(merge: true))
                        .catchError((_) {});
                    Navigator.pop(ctx);
                  },
                  child: Container(
                    width: 104,
                    height: 60,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: _wallpapers[i],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                        color: _wallpaperIdx == i
                            ? const Color(0xFF22D3EE)
                            : const Color(0xFF334155),
                        width: _wallpaperIdx == i ? 2.2 : 1,
                      ),
                    ),
                    child: Text(_wallpaperNames[i],
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: Colors.white)),
                  ),
                );
              }),
            ),
          ],
        ),
      ),
    );
  }

  void _openMsgActions(
      DocumentReference ref, Map<String, dynamic> d, bool me, String txt) {
    showModalBottomSheet(
      context: context,
      backgroundColor: const Color(0xFF0F172A),
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Quick reaction row
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: ['👍', '❤️', '😂', '😮', '😢', '🙏'].map((e) {
                return InkWell(
                  borderRadius: BorderRadius.circular(24),
                  onTap: () async {
                    Navigator.pop(ctx);
                    await ref.set({
                      'reactions': {widget.myUid: e}
                    }, SetOptions(merge: true));
                  },
                  child: Padding(
                    padding: const EdgeInsets.all(6),
                    child: Text(e, style: const TextStyle(fontSize: 26)),
                  ),
                );
              }).toList(),
            ),
            const Divider(color: Color(0xFF1F2937)),
            ListTile(
              leading: const Icon(Icons.reply_rounded, color: Color(0xFF38BDF8)),
              title: const Text('Reply'),
              onTap: () {
                Navigator.pop(ctx);
                setState(() {
                  _replyText = txt.isNotEmpty ? txt : 'Photo';
                  _replyAuthor = me ? 'You' : widget.peerName;
                });
              },
            ),
            if (txt.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.copy_rounded, color: Colors.white70),
                title: const Text('Copy'),
                onTap: () {
                  Clipboard.setData(ClipboardData(text: txt));
                  Navigator.pop(ctx);
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(content: Text('Copied!')),
                  );
                },
              ),
            if (me && txt.isNotEmpty)
              ListTile(
                leading: const Icon(Icons.edit_outlined, color: Color(0xFFFBBF24)),
                title: const Text('Edit'),
                onTap: () async {
                  Navigator.pop(ctx);
                  final ec = TextEditingController(text: txt);
                  final ok = await showDialog<bool>(
                    context: context,
                    builder: (dctx) => AlertDialog(
                      title: const Text('Edit Message'),
                      content: TextField(controller: ec, maxLines: 3),
                      actions: [
                        TextButton(
                            onPressed: () => Navigator.pop(dctx, false),
                            child: const Text('Cancel')),
                        FilledButton(
                            onPressed: () => Navigator.pop(dctx, true),
                            child: const Text('Save')),
                      ],
                    ),
                  );
                  if (ok == true && ec.text.trim().isNotEmpty) {
                    await ref.update({'text': ec.text.trim(), 'edited': true});
                  }
                },
              ),
            if (me)
              ListTile(
                leading:
                    const Icon(Icons.delete_outline, color: Colors.redAccent),
                title: const Text('Delete',
                    style: TextStyle(color: Colors.redAccent)),
                onTap: () async {
                  Navigator.pop(ctx);
                  await ref.delete();
                },
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final nowMs = DateTime.now().millisecondsSinceEpoch;
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance
          .collection('dms')
          .doc(_roomId)
          .snapshots(),
      builder: (context, roomSnap) {
        final rd = roomSnap.data?.data() ?? <String, dynamic>{};
        final peerTypingTs = toEpochMs(rd['typing_${widget.peerUid}']);
        final peerTyping = peerTypingTs > 0 && (nowMs - peerTypingTs) < 5500;
        final wpVal = rd['wallpaper'];
        final wpIdx = (wpVal is num &&
                wpVal.toInt() >= 0 &&
                wpVal.toInt() < _wallpapers.length)
            ? wpVal.toInt()
            : _wallpaperIdx;

        return Scaffold(
          appBar: AppBar(
            backgroundColor: const Color(0xFF060913),
            title: InkWell(
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => UserProfileScreen(
                    myUid: widget.myUid,
                    myName: widget.myName,
                    targetUid: widget.peerUid,
                  ),
                ),
              ),
              child: Row(
                children: [
                  userAvatar(widget.peerName, widget.peerPhoto, radius: 17),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(widget.peerName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 16)),
                        Text(
                          peerTyping
                              ? 'typing...'
                              : (widget.peerOnline ? 'Online' : 'Offline'),
                          style: TextStyle(
                            fontSize: 11,
                            color: (peerTyping || widget.peerOnline)
                                ? const Color(0xFF4ADE80)
                                : const Color(0xFF94A3B8),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            actions: [
              IconButton(
                tooltip: 'Chat Wallpaper',
                icon: const Icon(Icons.palette_outlined,
                    color: Color(0xFF38BDF8)),
                onPressed: _openWallpaperPicker,
              ),
            ],
          ),
          body: Container(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                colors: _wallpapers[wpIdx],
                begin: Alignment.topCenter,
                end: Alignment.bottomCenter,
              ),
            ),
            child: Column(
              children: [
                Expanded(
                  child: StreamBuilder<QuerySnapshot>(
                    stream: FirebaseFirestore.instance
                        .collection('dms')
                        .doc(_roomId)
                        .collection('messages')
                        .orderBy('createdAt', descending: true)
                        .limit(150)
                        .snapshots(),
                    builder: (context, snap) {
                      if (!snap.hasData) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      final msgs = snap.data!.docs.where((doc) {
                        final d = docMap(doc);
                        if (strVal(d, ['type']).startsWith('rtc_')) return false;
                        final t = strVal(d, ['text', 'message', 'body']);
                        final img = strVal(d, ['image', 'mediaUrl']);
                        return t.isNotEmpty || img.isNotEmpty;
                      }).toList()
                        ..sort((a, b) {
                          final ma = docMap(a);
                          final mb = docMap(b);
                          final ta = toEpochMs(ma['createdAt']) > 0
                              ? toEpochMs(ma['createdAt'])
                              : toEpochMs(ma['clientTs']);
                          final tb = toEpochMs(mb['createdAt']) > 0
                              ? toEpochMs(mb['createdAt'])
                              : toEpochMs(mb['clientTs']);
                          return tb.compareTo(ta);
                        });

                      if (msgs.isEmpty) {
                        return const Center(
                          child: Text('Say hi to start chatting!',
                              style: TextStyle(color: Color(0xFF94A3B8))),
                        );
                      }

                      return ListView.builder(
                        reverse: true,
                        padding: const EdgeInsets.all(12),
                        itemCount: msgs.length,
                        itemBuilder: (_, i) {
                          final doc = msgs[i];
                          final d = docMap(doc);
                          final me = strVal(d, ['authorId', 'uid', 'senderId']) ==
                              widget.myUid;
                          final txt = strVal(d, ['text', 'message', 'body']);
                          final img = strVal(d, ['image', 'mediaUrl']);
                          final replyTxt = strVal(d, ['replyText']);
                          final replyAuth = strVal(d, ['replyAuthor']);
                          final edited = d['edited'] == true;
                          final reacts = d['reactions'] is Map
                              ? (d['reactions'] as Map).values.toList()
                              : [];
                          final ts = toEpochMs(d['createdAt']) > 0
                              ? toEpochMs(d['createdAt'])
                              : toEpochMs(d['clientTs']);
                          final tm = formatClock(ts);

                          return Align(
                            alignment: me
                                ? Alignment.centerRight
                                : Alignment.centerLeft,
                            child: GestureDetector(
                              onLongPress: () =>
                                  _openMsgActions(doc.reference, d, me, txt),
                              child: Column(
                                crossAxisAlignment: me
                                    ? CrossAxisAlignment.end
                                    : CrossAxisAlignment.start,
                                children: [
                                  Container(
                                    margin:
                                        const EdgeInsets.symmetric(vertical: 3),
                                    padding: const EdgeInsets.symmetric(
                                        horizontal: 13, vertical: 9),
                                    constraints:
                                        const BoxConstraints(maxWidth: 280),
                                    decoration: BoxDecoration(
                                      color: me
                                          ? const Color(0xFF0E7490)
                                          : const Color(0xFF182235),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.end,
                                      children: [
                                        if (replyTxt.isNotEmpty)
                                          Container(
                                            margin: const EdgeInsets.only(
                                                bottom: 6),
                                            padding: const EdgeInsets.symmetric(
                                                horizontal: 8, vertical: 5),
                                            decoration: BoxDecoration(
                                              color: const Color(0x33000000),
                                              borderRadius:
                                                  BorderRadius.circular(8),
                                              border: const Border(
                                                left: BorderSide(
                                                  color: Color(0xFF38BDF8),
                                                  width: 3,
                                                ),
                                              ),
                                            ),
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                if (replyAuth.isNotEmpty)
                                                  Text(replyAuth,
                                                      style: const TextStyle(
                                                          fontSize: 10.5,
                                                          fontWeight:
                                                              FontWeight.w700,
                                                          color: Color(
                                                              0xFF38BDF8))),
                                                Text(replyTxt,
                                                    maxLines: 1,
                                                    overflow:
                                                        TextOverflow.ellipsis,
                                                    style: const TextStyle(
                                                        fontSize: 12,
                                                        color: Colors.white70)),
                                              ],
                                            ),
                                          ),
                                        if (img.isNotEmpty)
                                          Padding(
                                            padding: EdgeInsets.only(
                                                bottom: txt.isNotEmpty ? 6 : 2),
                                            child: GestureDetector(
                                              onTap: () => Navigator.push(
                                                context,
                                                MaterialPageRoute(
                                                  builder: (_) =>
                                                      ImageLightboxScreen(
                                                          url: img),
                                                ),
                                              ),
                                              child: ClipRRect(
                                                borderRadius:
                                                    BorderRadius.circular(12),
                                                child: Image.network(img,
                                                    width: 220,
                                                    fit: BoxFit.cover,
                                                    errorBuilder: (_, __, ___) =>
                                                        const Icon(Icons
                                                            .broken_image_outlined)),
                                              ),
                                            ),
                                          ),
                                        if (txt.isNotEmpty)
                                          Text(txt,
                                              style: const TextStyle(
                                                  fontSize: 14.5)),
                                        const SizedBox(height: 2),
                                        Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            if (edited)
                                              const Text('edited · ',
                                                  style: TextStyle(
                                                      fontSize: 9.5,
                                                      color: Color(0xAAFFFFFF))),
                                            if (tm.isNotEmpty)
                                              Text(tm,
                                                  style: const TextStyle(
                                                      fontSize: 10,
                                                      color: Color(0xCCFFFFFF))),
                                            if (me) ...[
                                              const SizedBox(width: 4),
                                              const Icon(Icons.done_all,
                                                  size: 13,
                                                  color: Color(0xFF4ADE80)),
                                            ],
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                  if (reacts.isNotEmpty)
                                    Container(
                                      margin: const EdgeInsets.only(
                                          bottom: 4, left: 6, right: 6),
                                      padding: const EdgeInsets.symmetric(
                                          horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: const Color(0xFF1E293B),
                                        borderRadius: BorderRadius.circular(12),
                                        border: Border.all(
                                            color: const Color(0xFF334155)),
                                      ),
                                      child: Text(reacts.join(' '),
                                          style: const TextStyle(fontSize: 12)),
                                    ),
                                ],
                              ),
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
                if (_replyText != null)
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    color: const Color(0xFF0F172A),
                    child: Row(
                      children: [
                        const Icon(Icons.reply_rounded,
                            size: 18, color: Color(0xFF38BDF8)),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            'Replying to ${_replyAuthor ?? ''}: $_replyText',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 12, color: Colors.white70),
                          ),
                        ),
                        IconButton(
                          icon: const Icon(Icons.close, size: 18),
                          onPressed: () => setState(() {
                            _replyText = null;
                            _replyAuthor = null;
                          }),
                        ),
                      ],
                    ),
                  ),
                SafeArea(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 10),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () {
                            const emojis = [
                              '😀', '😂', '😍', '🥰', '😘', '😎', '🥺', '😭',
                              '👍', '❤️', '🔥', '✨', '🎉', '🙏', '💯', '🤝',
                              '😅', '🤩', '😉', '🤗', '😴', '🤔', '👏', '💐',
                            ];
                            showModalBottomSheet(
                              context: context,
                              backgroundColor: const Color(0xFF0F172A),
                              shape: const RoundedRectangleBorder(
                                borderRadius: BorderRadius.vertical(
                                    top: Radius.circular(20)),
                              ),
                              builder: (ctx) => Padding(
                                padding: const EdgeInsets.all(14),
                                child: Wrap(
                                  spacing: 10,
                                  runSpacing: 10,
                                  children: emojis
                                      .map((e) => InkWell(
                                            onTap: () {
                                              _msg.text += e;
                                              _msg.selection =
                                                  TextSelection.fromPosition(
                                                      TextPosition(
                                                          offset:
                                                              _msg.text.length));
                                              Navigator.pop(ctx);
                                            },
                                            child: Padding(
                                              padding: const EdgeInsets.all(6),
                                              child: Text(e,
                                                  style: const TextStyle(
                                                      fontSize: 28)),
                                            ),
                                          ))
                                      .toList(),
                                ),
                              ),
                            );
                          },
                          icon: const Icon(Icons.emoji_emotions_outlined,
                              color: Color(0xFFFBBF24)),
                        ),
                        IconButton(
                          onPressed: _uploading ? null : _sendImage,
                          icon: _uploading
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                      strokeWidth: 2))
                              : const Icon(Icons.photo_library_outlined,
                                  color: Color(0xFF06B6D4)),
                        ),
                        Expanded(
                          child: TextField(
                            controller: _msg,
                            onChanged: _onInputChanged,
                            onSubmitted: (_) => _sendText(),
                            decoration: InputDecoration(
                              hintText: 'Message...',
                              filled: true,
                              fillColor: const Color(0x18FFFFFF),
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 10),
                              border: OutlineInputBorder(
                                borderRadius: BorderRadius.circular(24),
                                borderSide: BorderSide.none,
                              ),
                            ),
                          ),
                        ),
                        const SizedBox(width: 6),
                        IconButton.filled(
                          onPressed: _sendText,
                          icon: const Icon(Icons.send_rounded),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

// ============================================================
// IMAGE LIGHTBOX (Fullscreen Pinch-to-Zoom Viewer)
// ============================================================
class ImageLightboxScreen extends StatelessWidget {
  final String url;
  const ImageLightboxScreen({super.key, required this.url});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        iconTheme: const IconThemeData(color: Colors.white),
      ),
      body: Center(
        child: InteractiveViewer(
          minScale: 0.7,
          maxScale: 4.5,
          child: Image.network(
            url,
            fit: BoxFit.contain,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.broken_image_outlined, color: Colors.white54, size: 64),
          ),
        ),
      ),
    );
  }
}

// ============================================================
// NOTIFICATIONS / ALERTS FEED
// ============================================================
class NotificationsScreen extends StatelessWidget {
  final String myUid;
  const NotificationsScreen({super.key, required this.myUid});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF060913),
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Alerts & Activity',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('posts')
            .where('authorId', isEqualTo: myUid)
            .limit(40)
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final List<Map<String, dynamic>> items = [];
          for (final d in snap.data!.docs) {
            final m = d.data();
            final title = (m['text'] ?? 'your post').toString();
            final shortTitle =
                title.length > 32 ? '${title.substring(0, 32)}...' : title;
            final likes = m['likes'] is List ? (m['likes'] as List).length : 0;
            final comments =
                m['comments'] is List ? (m['comments'] as List) : [];
            if (likes > 0) {
              items.add({
                'icon': Icons.thumb_up_rounded,
                'color': const Color(0xFF38BDF8),
                'text': '$likes people liked "$shortTitle"',
                'ts': toEpochMs(m['createdAt']),
              });
            }
            for (final c in comments.take(3)) {
              if (c is Map) {
                items.add({
                  'icon': Icons.comment_rounded,
                  'color': const Color(0xFF4ADE80),
                  'text':
                      '${c['authorName'] ?? 'Someone'} commented: ${c['text'] ?? ''}',
                  'ts': toEpochMs(c['createdAt']),
                });
              }
            }
          }
          items.sort((a, b) => (b['ts'] as int).compareTo(a['ts'] as int));
          if (items.isEmpty) {
            return const Center(
              child: Text('No alerts yet.',
                  style: TextStyle(color: Color(0xFF94A3B8))),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.all(12),
            itemCount: items.length,
            separatorBuilder: (_, __) =>
                const Divider(height: 1, color: Color(0xFF1F2937)),
            itemBuilder: (_, i) {
              final it = items[i];
              return ListTile(
                leading: CircleAvatar(
                  backgroundColor: const Color(0xFF141B29),
                  child: Icon(it['icon'] as IconData,
                      color: it['color'] as Color, size: 20),
                ),
                title: Text(it['text'] as String,
                    style: const TextStyle(fontSize: 13.5)),
              );
            },
          );
        },
      ),
    );
  }
}

// ============================================================
// OTHER USER PROFILE VIEW
// ============================================================
class UserProfileScreen extends StatelessWidget {
  final String myUid;
  final String myName;
  final String targetUid;
  const UserProfileScreen({
    super.key,
    required this.myUid,
    required this.myName,
    required this.targetUid,
  });

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF060913),
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Profile',
            style: TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
        stream: FirebaseFirestore.instance
            .collection('users')
            .doc(targetUid)
            .snapshots(),
        builder: (context, snap) {
          if (!snap.hasData) {
            return const Center(child: CircularProgressIndicator());
          }
          final d = snap.data?.data() ?? <String, dynamic>{};
          final name = (d['name'] ?? d['displayName'] ?? 'User').toString();
          final username = (d['username'] ?? '').toString();
          final bio = (d['bio'] ?? '').toString();
          final work = (d['work'] ?? '').toString();
          final city = (d['city'] ?? '').toString();
          final photo = (d['photoURL'] ?? d['avatar'] ?? '').toString();
          final followers = d['followers'] is List
              ? List<String>.from(
                  (d['followers'] as List).map((e) => e.toString()))
              : <String>[];
          final following = d['following'] is List
              ? (d['following'] as List).length
              : 0;
          final isFollowing = followers.contains(myUid);

          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Center(child: userAvatar(name, photo, radius: 46)),
              const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(name,
                      style: const TextStyle(
                          fontSize: 20, fontWeight: FontWeight.w900)),
                  const SizedBox(width: 6),
                  const Icon(Icons.verified,
                      color: Color(0xFF3B82F6), size: 19),
                ],
              ),
              if (username.isNotEmpty)
                Center(
                  child: Text('@$username',
                      style: const TextStyle(color: Color(0xFF94A3B8))),
                ),
              if (bio.isNotEmpty) ...[
                const SizedBox(height: 8),
                Center(child: Text(bio, textAlign: TextAlign.center)),
              ],
              if (work.isNotEmpty || city.isNotEmpty) ...[
                const SizedBox(height: 6),
                Center(
                  child: Text(
                    [
                      if (work.isNotEmpty) work,
                      if (city.isNotEmpty) 'Lives in $city',
                    ].join(' · '),
                    style: const TextStyle(
                        fontSize: 12.5, color: Color(0xFF94A3B8)),
                  ),
                ),
              ],
              const SizedBox(height: 16),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  Column(children: [
                    Text('${followers.length}',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                    const Text('Followers',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                  ]),
                  Column(children: [
                    Text('$following',
                        style: const TextStyle(
                            fontSize: 18, fontWeight: FontWeight.w800)),
                    const Text('Following',
                        style:
                            TextStyle(fontSize: 12, color: Color(0xFF94A3B8))),
                  ]),
                ],
              ),
              if (targetUid != myUid) ...[
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        onPressed: () async {
                          final targetRef = FirebaseFirestore.instance
                              .collection('users')
                              .doc(targetUid);
                          final meRef = FirebaseFirestore.instance
                              .collection('users')
                              .doc(myUid);
                          if (isFollowing) {
                            await targetRef.set({
                              'followers': FieldValue.arrayRemove([myUid])
                            }, SetOptions(merge: true));
                            await meRef.set({
                              'following': FieldValue.arrayRemove([targetUid])
                            }, SetOptions(merge: true));
                          } else {
                            await targetRef.set({
                              'followers': FieldValue.arrayUnion([myUid])
                            }, SetOptions(merge: true));
                            await meRef.set({
                              'following': FieldValue.arrayUnion([targetUid])
                            }, SetOptions(merge: true));
                          }
                        },
                        child: Text(isFollowing ? 'Following' : 'Follow'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton(
                        onPressed: () => Navigator.push(
                          context,
                          MaterialPageRoute(
                            builder: (_) => ChatScreen(
                              myUid: myUid,
                              myName: myName,
                              peerUid: targetUid,
                              peerName: name,
                              peerPhoto: photo,
                              peerOnline: d['isOnline'] == true,
                            ),
                          ),
                        ),
                        child: const Text('Message'),
                      ),
                    ),
                  ],
                ),
              ],
            ],
          );
        },
      ),
    );
  }
}

// ============================================================
// CREATE GROUP & GROUP CHAT
// ============================================================
class CreateGroupScreen extends StatefulWidget {
  final String myUid;
  final String myName;
  const CreateGroupScreen({
    super.key,
    required this.myUid,
    required this.myName,
  });

  @override
  State<CreateGroupScreen> createState() => _CreateGroupScreenState();
}

class _CreateGroupScreenState extends State<CreateGroupScreen> {
  final _name = TextEditingController();
  final Set<String> _selected = {};
  bool _creating = false;

  Future<void> _create() async {
    final gname = _name.text.trim();
    if (gname.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Enter a group name.')),
      );
      return;
    }
    setState(() => _creating = true);
    try {
      final members = [widget.myUid, ..._selected];
      final ref = await FirebaseFirestore.instance.collection('groups').add({
        'name': gname,
        'members': members,
        'createdBy': widget.myUid,
        'createdAt': FieldValue.serverTimestamp(),
      });
      if (mounted) {
        Navigator.pushReplacement(
          context,
          MaterialPageRoute(
            builder: (_) => GroupChatScreen(
              groupId: ref.id,
              groupName: gname,
              myUid: widget.myUid,
              myName: widget.myName,
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _creating = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF060913),
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Create Group',
            style: TextStyle(fontWeight: FontWeight.w800)),
        actions: [
          TextButton(
            onPressed: _creating ? null : _create,
            child: const Text('CREATE',
                style: TextStyle(
                    color: Color(0xFF22D3EE), fontWeight: FontWeight.w800)),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(14),
            child: TextField(
              controller: _name,
              decoration: InputDecoration(
                hintText: 'Group name (e.g. Friends Adda)',
                filled: true,
                fillColor: const Color(0xFF141B29),
                border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none),
              ),
            ),
          ),
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('users')
                  .limit(60)
                  .snapshots(),
              builder: (context, snap) {
                final docs = (snap.data?.docs ?? [])
                    .where((d) => d.id != widget.myUid)
                    .toList();
                return ListView.builder(
                  itemCount: docs.length,
                  itemBuilder: (_, i) {
                    final u = docs[i];
                    final d = u.data();
                    final nm =
                        (d['name'] ?? d['displayName'] ?? 'User').toString();
                    final ph = (d['photoURL'] ?? d['avatar'] ?? '').toString();
                    final sel = _selected.contains(u.id);
                    return CheckboxListTile(
                      value: sel,
                      onChanged: (v) => setState(() {
                        if (v == true) {
                          _selected.add(u.id);
                        } else {
                          _selected.remove(u.id);
                        }
                      }),
                      secondary: userAvatar(nm, ph, radius: 19),
                      title: Text(nm),
                    );
                  },
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class GroupChatScreen extends StatefulWidget {
  final String groupId;
  final String groupName;
  final String myUid;
  final String myName;
  const GroupChatScreen({
    super.key,
    required this.groupId,
    required this.groupName,
    required this.myUid,
    required this.myName,
  });

  @override
  State<GroupChatScreen> createState() => _GroupChatScreenState();
}

class _GroupChatScreenState extends State<GroupChatScreen> {
  final _msg = TextEditingController();

  Future<void> _send() async {
    final t = _msg.text.trim();
    if (t.isEmpty) return;
    _msg.clear();
    await FirebaseFirestore.instance
        .collection('groups')
        .doc(widget.groupId)
        .collection('messages')
        .add({
      'authorId': widget.myUid,
      'authorName': widget.myName,
      'text': t,
      'createdAt': FieldValue.serverTimestamp(),
      'clientTs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: const Color(0xFF060913),
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: Text(widget.groupName,
            style: const TextStyle(fontWeight: FontWeight.w800)),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
              stream: FirebaseFirestore.instance
                  .collection('groups')
                  .doc(widget.groupId)
                  .collection('messages')
                  .orderBy('createdAt', descending: true)
                  .limit(120)
                  .snapshots(),
              builder: (context, snap) {
                final docs = snap.data?.docs ?? [];
                if (docs.isEmpty) {
                  return const Center(
                    child: Text('Start the group chat!',
                        style: TextStyle(color: Color(0xFF94A3B8))),
                  );
                }
                return ListView.builder(
                  reverse: true,
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (_, i) {
                    final d = docs[i].data();
                    final me = d['authorId'] == widget.myUid;
                    return Align(
                      alignment:
                          me ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.symmetric(vertical: 3),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 12, vertical: 8),
                        decoration: BoxDecoration(
                          color: me
                              ? const Color(0xFF0E7490)
                              : const Color(0xFF182235),
                          borderRadius: BorderRadius.circular(14),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (!me)
                              Text((d['authorName'] ?? 'User').toString(),
                                  style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: Color(0xFF38BDF8))),
                            Text((d['text'] ?? '').toString(),
                                style: const TextStyle(fontSize: 14)),
                          ],
                        ),
                      ),
                    );
                  },
                );
              },
            ),
          ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(10, 4, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _msg,
                      onSubmitted: (_) => _send(),
                      decoration: InputDecoration(
                        hintText: 'Group message...',
                        filled: true,
                        fillColor: const Color(0x18FFFFFF),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(24),
                          borderSide: BorderSide.none,
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filled(
                    onPressed: _send,
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
