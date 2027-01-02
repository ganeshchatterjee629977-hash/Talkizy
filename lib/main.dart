import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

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

String strVal(Map<String, dynamic> m, List<String> keys, [String fallback = '']) {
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
  final ms = toEpochMs(createdAt) > 0 ? toEpochMs(createdAt) : toEpochMs(clientTs);
  if (ms <= 0) return '';
  final dt = DateTime.fromMillisecondsSinceEpoch(ms);
  final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final m = dt.minute.toString().padLeft(2, '0');
  final ap = dt.hour >= 12 ? 'PM' : 'AM';
  return '$h:$m $ap';
}

BoxDecoration glassBox({double radius = 20, Color color = const Color(0x14FFFFFF)}) =>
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

class TalkizyApp extends StatelessWidget {
  const TalkizyApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Talkizy',
      theme: ThemeData(
        brightness: Brightness.dark,
        useMaterial3: true,
        scaffoldBackgroundColor: const Color(0xFF060913),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF6366F1),
          secondary: Color(0xFF06B6D4),
          surface: Color(0xFF0F172A),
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
          final user = snap.data;
          return user == null ? const AuthScreen() : TalkizyShell(user: user);
        },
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
  bool _isLogin = true;
  bool _busy = false;
  String? _err;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _err = null;
    });
    try {
      final email = _email.text.trim();
      final pass = _pass.text.trim();
      if (_isLogin) {
        await FirebaseAuth.instance
            .signInWithEmailAndPassword(email: email, password: pass);
      } else {
        final cred = await FirebaseAuth.instance
            .createUserWithEmailAndPassword(email: email, password: pass);
        await FirebaseFirestore.instance
            .collection('users')
            .doc(cred.user!.uid)
            .set({
          'uid': cred.user!.uid,
          'email': email,
          'name': email.split('@').first,
          'createdAt': FieldValue.serverTimestamp(),
        }, SetOptions(merge: true));
      }
    } catch (e) {
      setState(() => _err = e.toString().replaceAll(RegExp(r'\[.*?\] '), ''));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0A0F24), Color(0xFF060913), Color(0xFF071A24)],
          ),
        ),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(22),
            child: Container(
              padding: const EdgeInsets.all(24),
              decoration: glassBox(radius: 26),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Talkizy',
                      style:
                          TextStyle(fontSize: 32, fontWeight: FontWeight.w800)),
                  const SizedBox(height: 4),
                  Text(
                    _isLogin ? 'Login with your account' : 'Create new account',
                    style: const TextStyle(color: Color(0xFF94A3B8)),
                  ),
                  const SizedBox(height: 20),
                  TextField(
                    controller: _email,
                    keyboardType: TextInputType.emailAddress,
                    decoration: InputDecoration(
                      labelText: 'Email',
                      filled: true,
                      fillColor: const Color(0x10FFFFFF),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _pass,
                    obscureText: true,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      filled: true,
                      fillColor: const Color(0x10FFFFFF),
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                    ),
                  ),
                  if (_err != null) ...[
                    const SizedBox(height: 10),
                    Text(_err!,
                        style: const TextStyle(color: Colors.redAccent)),
                  ],
                  const SizedBox(height: 18),
                  SizedBox(
                    width: double.infinity,
                    height: 48,
                    child: FilledButton(
                      onPressed: _busy ? null : _submit,
                      child: Text(_busy
                          ? 'Please wait...'
                          : (_isLogin ? 'Login' : 'Sign Up')),
                    ),
                  ),
                  TextButton(
                    onPressed: () => setState(() => _isLogin = !_isLogin),
                    child: Text(_isLogin
                        ? 'New here? Create account'
                        : 'Already have account? Login'),
                  ),
                ],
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
  int _tab = 0;
  int _feedMode = 0; // 0 = For You, 1 = Following
  String _search = '';

  String get _myName =>
      widget.user.displayName ??
      (widget.user.email ?? 'Talkizy User').split('@').first;

  void _toast(String msg) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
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

  void _openCreatePost() {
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
            18, 18, 18, MediaQuery.of(ctx).viewInsets.bottom + 18),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Create Post',
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(
              controller: ctrl,
              maxLines: 4,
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
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () async {
                  final text = ctrl.text.trim();
                  if (text.isEmpty) return;
                  Navigator.pop(ctx);
                  await FirebaseFirestore.instance.collection('posts').add({
                    'authorId': widget.user.uid,
                    'authorName': _myName,
                    'authorPhoto': widget.user.photoURL ?? '',
                    'text': text,
                    'image': '',
                    'videoUrl': '',
                    'likes': [],
                    'comments': [],
                    'createdAt': FieldValue.serverTimestamp(),
                    'clientTs': DateTime.now().millisecondsSinceEpoch,
                  });
                  _toast('Post published!');
                },
                icon: const Icon(Icons.send_rounded),
                label: const Text('Post'),
              ),
            ),
          ],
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
                        child: Text('No comments yet.',
                            style: TextStyle(color: Color(0xFF94A3B8))))
                    : ListView.builder(
                        itemCount: comments.length,
                        itemBuilder: (_, i) {
                          final c = comments[i];
                          final name = c is Map
                              ? (c['authorName'] ?? c['name'] ?? 'User')
                                  .toString()
                              : 'User';
                          final body = c is Map
                              ? (c['text'] ?? c['body'] ?? '').toString()
                              : c.toString();
                          return Container(
                            margin: const EdgeInsets.only(bottom: 8),
                            padding: const EdgeInsets.all(10),
                            decoration: glassBox(radius: 12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 13)),
                                const SizedBox(height: 2),
                                Text(body,
                                    style: const TextStyle(fontSize: 13.5)),
                              ],
                            ),
                          );
                        },
                      ),
              ),
              const SizedBox(height: 8),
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
                      final t = ctrl.text.trim();
                      if (t.isEmpty) return;
                      await FirebaseFirestore.instance
                          .collection('posts')
                          .doc(postId)
                          .update({
                        'comments': FieldValue.arrayUnion([
                          {
                            'authorId': widget.user.uid,
                            'authorName': _myName,
                            'text': t,
                            'ts': DateTime.now().millisecondsSinceEpoch,
                          }
                        ])
                      });
                      if (ctx.mounted) Navigator.pop(ctx);
                      _toast('Comment added!');
                    },
                    icon: const Icon(Icons.send_rounded),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  void _openPrivacy() {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF0F172A),
        title: const Text('Privacy, Terms & Guidelines'),
        content: const SingleChildScrollView(
          child: Text(
            'Talkizy respects your privacy.\n\n'
            '• Your messages and posts are stored securely in Firebase.\n'
            '• Do not post spam, harassment, hate speech, or harmful content.\n'
            '• You can block/report users or request account deletion anytime.\n'
            '• App ID: com.talkizy.app (Phase 2 Native Flutter)',
            style: TextStyle(color: Color(0xFFCBD5E1), height: 1.4),
          ),
        ),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(ctx), child: const Text('Close')),
        ],
      ),
    );
  }

  Widget _homeTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .limit(35)
          .snapshots(),
      builder: (context, snap) {
        if (snap.hasError) {
          return Center(child: Text('Error loading feed: ${snap.error}'));
        }
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = List.of(snap.data!.docs);
        all.sort((a, b) {
          final da = docMap(a);
          final db = docMap(b);
          final ma = toEpochMs(da['createdAt']) > 0
              ? toEpochMs(da['createdAt'])
              : toEpochMs(da['clientTs']);
          final mb = toEpochMs(db['createdAt']) > 0
              ? toEpochMs(db['createdAt'])
              : toEpochMs(db['clientTs']);
          return mb.compareTo(ma);
        });
        final stories = all.where((d) => docMap(d)['type'] == 'story').toList();
        final feed = all.where((d) => docMap(d)['type'] != 'story').toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          children: [
            // Quick Create Post Card
            InkWell(
              onTap: _openCreatePost,
              borderRadius: BorderRadius.circular(18),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: glassBox(radius: 18),
                child: Row(
                  children: [
                    userAvatar(_myName, widget.user.photoURL ?? '', radius: 18),
                    const SizedBox(width: 10),
                    const Expanded(
                      child: Text("What's on your mind?",
                          style: TextStyle(color: Color(0xFF94A3B8))),
                    ),
                    const Icon(Icons.photo_library_outlined,
                        color: Color(0xFF06B6D4), size: 22),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 12),
            // Tall Glowing Stories Strip
            SizedBox(
              height: 138,
              child: ListView.separated(
                scrollDirection: Axis.horizontal,
                itemCount: stories.length + 1,
                separatorBuilder: (_, __) => const SizedBox(width: 10),
                itemBuilder: (context, i) {
                  if (i == 0) {
                    return InkWell(
                      onTap: _openCreatePost,
                      borderRadius: BorderRadius.circular(18),
                      child: Container(
                        width: 92,
                        decoration: glassBox(radius: 18),
                        child: const Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            CircleAvatar(
                              radius: 20,
                              backgroundColor: Color(0xFF6366F1),
                              child: Icon(Icons.add, color: Colors.white),
                            ),
                            SizedBox(height: 8),
                            Text('Create\nStory',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.w600)),
                          ],
                        ),
                      ),
                    );
                  }
                  final sd = docMap(stories[i - 1]);
                  final sName = strVal(sd, ['authorName', 'name'], 'Story');
                  final sImg = strVal(sd, ['image', 'photoURL']);
                  return Container(
                    width: 92,
                    padding: const EdgeInsets.all(2),
                    decoration: BoxDecoration(
                      borderRadius: BorderRadius.circular(18),
                      gradient: const LinearGradient(
                        colors: [Color(0xFF6366F1), Color(0xFF06B6D4)],
                      ),
                    ),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(16),
                      child: Stack(
                        fit: StackFit.expand,
                        children: [
                          Container(color: const Color(0xFF0F172A)),
                          if (sImg.isNotEmpty) smartImage(sImg, height: 134),
                          Align(
                            alignment: Alignment.bottomLeft,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(6),
                              color: const Color(0x99000000),
                              child: Text(sName,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w600)),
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
            // For You | Following Pills
            Row(
              children: [
                ChoiceChip(
                  label: const Text('For You'),
                  selected: _feedMode == 0,
                  onSelected: (_) => setState(() => _feedMode = 0),
                ),
                const SizedBox(width: 8),
                ChoiceChip(
                  label: const Text('Following'),
                  selected: _feedMode == 1,
                  onSelected: (_) => setState(() => _feedMode = 1),
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (feed.isEmpty)
              const Padding(
                padding: EdgeInsets.all(40),
                child: Center(child: Text('No posts yet.')),
              ),
            for (final doc in feed) _postCard(doc),
          ],
        );
      },
    );
  }

  Widget _postCard(DocumentSnapshot doc) {
    final d = docMap(doc);
    final author = strVal(d, ['authorName', 'userName', 'name'], 'Talkizy User');
    final avatar = strVal(d, ['authorPhoto', 'photoURL', 'avatar']);
    final text = strVal(d, ['text', 'caption', 'content']);
    final img = strVal(d, ['image', 'imageUrl', 'mediaUrl']);
    final videoUrl = strVal(d, ['videoUrl']);
    final likes = (d['likes'] is List) ? List.from(d['likes'] as List) : [];
    final comments =
        (d['comments'] is List) ? List.from(d['comments'] as List) : [];
    final liked = likes.contains(widget.user.uid);
    final timeStr = fmtTime(d['createdAt'], d['clientTs']);

    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      decoration: glassBox(radius: 22),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              children: [
                userAvatar(author, avatar, radius: 19),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(author,
                          style: const TextStyle(
                              fontWeight: FontWeight.w700, fontSize: 15)),
                      if (timeStr.isNotEmpty)
                        Text(timeStr,
                            style: const TextStyle(
                                color: Color(0xFF94A3B8), fontSize: 11)),
                    ],
                  ),
                ),
                if (videoUrl.isNotEmpty)
                  const Icon(Icons.play_circle_outline,
                      color: Color(0xFF06B6D4), size: 22),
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
          if (img.isNotEmpty) smartImage(img, height: 260),
          if (videoUrl.isNotEmpty && img.isEmpty)
            Container(
              height: 160,
              width: double.infinity,
              color: const Color(0xFF0B1120),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.play_circle_fill,
                      size: 48, color: Color(0xFF06B6D4)),
                  SizedBox(height: 6),
                  Text('Video Reel',
                      style: TextStyle(color: Color(0xFF94A3B8))),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: () => _toggleLike(doc.id, likes),
                  icon: Icon(
                    liked ? Icons.favorite : Icons.favorite_border,
                    size: 20,
                    color: liked ? Colors.pinkAccent : const Color(0xFFCBD5E1),
                  ),
                  label: Text('${likes.length}',
                      style: const TextStyle(color: Color(0xFFE2E8F0))),
                ),
                TextButton.icon(
                  onPressed: () => _openComments(doc.id, comments),
                  icon: const Icon(Icons.chat_bubble_outline,
                      size: 18, color: Color(0xFFCBD5E1)),
                  label: Text('${comments.length}',
                      style: const TextStyle(color: Color(0xFFE2E8F0))),
                ),
                const Spacer(),
                IconButton(
                  onPressed: () => _toast('Share coming soon!'),
                  icon: const Icon(Icons.share_outlined,
                      size: 18, color: Color(0xFF94A3B8)),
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
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
          child: TextField(
            onChanged: (v) => setState(() => _search = v.trim().toLowerCase()),
            decoration: InputDecoration(
              hintText: 'Search users...',
              prefixIcon: const Icon(Icons.search),
              filled: true,
              fillColor: const Color(0x14FFFFFF),
              contentPadding: const EdgeInsets.symmetric(vertical: 0),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(24),
                borderSide: BorderSide.none,
              ),
            ),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance
                .collection('users')
                .limit(50)
                .snapshots(),
            builder: (context, snap) {
              if (!snap.hasData) {
                return const Center(child: CircularProgressIndicator());
              }
              final docs = snap.data!.docs.where((doc) {
                if (doc.id == widget.user.uid) return false;
                if (_search.isEmpty) return true;
                final d = docMap(doc);
                final name = strVal(d, ['name', 'displayName', 'username', 'email']).toLowerCase();
                return name.contains(_search);
              }).toList();
              if (docs.isEmpty) {
                return const Center(child: Text('No users found.'));
              }
              return ListView.separated(
                padding: const EdgeInsets.all(12),
                itemCount: docs.length,
                separatorBuilder: (_, __) => const SizedBox(height: 10),
                itemBuilder: (context, i) {
                  final doc = docs[i];
                  final d = docMap(doc);
                  final name = strVal(d, ['name', 'displayName', 'username', 'email'], 'User');
                  final photo = strVal(d, ['photoURL', 'avatar', 'photo']);
                  final bio = strVal(d, ['bio', 'status'], 'Tap to open chat');
                  final online = d['isOnline'] == true;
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
                      padding: const EdgeInsets.all(12),
                      decoration: glassBox(radius: 18),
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
                                      color: const Color(0xFF4ADE80),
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
                                Text(name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700,
                                        fontSize: 15.5)),
                                Text(bio,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: const TextStyle(
                                        color: Color(0xFF94A3B8),
                                        fontSize: 13)),
                              ],
                            ),
                          ),
                          const Icon(Icons.chevron_right,
                              color: Color(0x88FFFFFF)),
                        ],
                      ),
                    ),
                  );
                },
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
          .limit(30)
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
              child: const Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(Icons.play_circle_fill,
                      size: 62, color: Color(0xFF06B6D4)),
                  SizedBox(height: 10),
                  Text('Talkizy Reels',
                      style:
                          TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
                  SizedBox(height: 6),
                  Text('No video reels found yet.',
                      style: TextStyle(color: Color(0xFF94A3B8))),
                ],
              ),
            ),
          );
        }
        return PageView.builder(
          scrollDirection: Axis.vertical,
          itemCount: reels.length,
          itemBuilder: (_, i) {
            final d = docMap(reels[i]);
            final author = strVal(d, ['authorName', 'name'], 'Creator');
            final caption = strVal(d, ['text', 'caption']);
            final likes =
                (d['likes'] is List) ? (d['likes'] as List).length : 0;
            return Container(
              margin: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(26),
                gradient: const LinearGradient(
                  begin: Alignment.topLeft,
                  end: Alignment.bottomRight,
                  colors: [Color(0xFF1E1B4B), Color(0xFF082F49)],
                ),
                border: Border.all(color: const Color(0x26FFFFFF)),
              ),
              child: Stack(
                children: [
                  const Center(
                    child: Icon(Icons.play_circle_fill,
                        size: 76, color: Color(0xCC06B6D4)),
                  ),
                  Positioned(
                    left: 18,
                    right: 18,
                    bottom: 24,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('@$author',
                            style: const TextStyle(
                                fontSize: 18, fontWeight: FontWeight.bold)),
                        if (caption.isNotEmpty) ...[
                          const SizedBox(height: 6),
                          Text(caption,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Color(0xFFE2E8F0), fontSize: 14)),
                        ],
                        const SizedBox(height: 10),
                        Row(
                          children: [
                            const Icon(Icons.favorite,
                                color: Colors.pinkAccent, size: 18),
                            const SizedBox(width: 6),
                            Text('$likes likes'),
                          ],
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _profileTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: glassBox(radius: 26),
          child: Column(
            children: [
              Container(
                padding: const EdgeInsets.all(3),
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: LinearGradient(
                    colors: [Color(0xFF6366F1), Color(0xFF06B6D4)],
                  ),
                ),
                child:
                    userAvatar(_myName, widget.user.photoURL ?? '', radius: 42),
              ),
              const SizedBox(height: 12),
              Text(_myName,
                  style: const TextStyle(
                      fontSize: 21, fontWeight: FontWeight.bold)),
              Text(widget.user.email ?? '',
                  style: const TextStyle(color: Color(0xFF94A3B8))),
            ],
          ),
        ),
        const SizedBox(height: 14),
        // Grouped Settings Card (BaatCheet v90 style)
        Container(
          decoration: glassBox(radius: 22),
          child: Column(
            children: [
              ListTile(
                leading: const Icon(Icons.notifications_active,
                    color: Color(0xFF06B6D4)),
                title: const Text('Test Notification'),
                subtitle: const Text('Check push alert setup'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _toast('Test Notification — FCM wiring next!'),
              ),
              const Divider(height: 1, color: Color(0x1FFFFFFF)),
              ListTile(
                leading:
                    const Icon(Icons.auto_awesome, color: Color(0xFFA78BFA)),
                title: const Text('Saathi AI Assistant'),
                subtitle: const Text('Coming in next update'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _toast('Saathi AI Worker connects next!'),
              ),
              const Divider(height: 1, color: Color(0x1FFFFFFF)),
              ListTile(
                leading: const Icon(Icons.shield_outlined,
                    color: Color(0xFF4ADE80)),
                title: const Text('Privacy, Terms & Guidelines'),
                trailing: const Icon(Icons.chevron_right),
                onTap: _openPrivacy,
              ),
              const Divider(height: 1, color: Color(0x1FFFFFFF)),
              ListTile(
                leading: const Icon(Icons.logout, color: Colors.redAccent),
                title: const Text('Logout',
                    style: TextStyle(color: Colors.redAccent)),
                onTap: () => FirebaseAuth.instance.signOut(),
              ),
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_homeTab(), _chatsTab(), _reelsTab(), _profileTab()];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Talkizy',
            style: TextStyle(fontWeight: FontWeight.w800, fontSize: 22)),
        actions: [
          IconButton(
            onPressed: _openCreatePost,
            icon: const Icon(Icons.add_box_outlined),
          ),
          IconButton(
            onPressed: () => setState(() => _tab = 1),
            icon: const Icon(Icons.chat_bubble_outline),
          ),
          IconButton(
            onPressed: () => setState(() => _tab = 3),
            icon: const Icon(Icons.settings_outlined),
          ),
        ],
      ),
      body: pages[_tab],
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF0B1120),
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home_rounded), label: 'Home'),
          NavigationDestination(
              icon: Icon(Icons.chat_bubble_rounded), label: 'Chats'),
          NavigationDestination(
              icon: Icon(Icons.play_circle_rounded), label: 'Reels'),
          NavigationDestination(
              icon: Icon(Icons.person_rounded), label: 'Profile'),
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
  final _ctrl = TextEditingController();

  String get _chatId => widget.myUid.compareTo(widget.peerUid) < 0
      ? '${widget.myUid}_${widget.peerUid}'
      : '${widget.peerUid}_${widget.myUid}';

  Future<void> _send() async {
    final text = _ctrl.text.trim();
    if (text.isEmpty) return;
    _ctrl.clear();
    await FirebaseFirestore.instance
        .collection('dms')
        .doc(_chatId)
        .collection('messages')
        .add({
      'authorId': widget.myUid,
      'authorName': widget.myName,
      'text': text,
      'image': '',
      'createdAt': FieldValue.serverTimestamp(),
      'clientTs': DateTime.now().millisecondsSinceEpoch,
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B1120),
        titleSpacing: 0,
        title: Row(
          children: [
            userAvatar(widget.peerName, widget.peerPhoto, radius: 18),
            const SizedBox(width: 10),
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(widget.peerName, style: const TextStyle(fontSize: 16)),
                Text(
                  widget.peerOnline ? 'Online' : 'Talkizy',
                  style: TextStyle(
                    fontSize: 11,
                    color: widget.peerOnline
                        ? const Color(0xFF4ADE80)
                        : const Color(0xFF94A3B8),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topCenter,
            end: Alignment.bottomCenter,
            colors: [Color(0xFF070C1A), Color(0xFF050811)],
          ),
        ),
        child: Column(
          children: [
            Expanded(
              child: StreamBuilder<QuerySnapshot>(
                stream: FirebaseFirestore.instance
                    .collection('dms')
                    .doc(_chatId)
                    .collection('messages')
                    .limit(100)
                    .snapshots(),
                builder: (context, snap) {
                  if (!snap.hasData) {
                    return const Center(child: CircularProgressIndicator());
                  }
                  final docs = List.of(snap.data!.docs).where((doc) {
                    final d = docMap(doc);
                    final t = strVal(d, ['text', 'message', 'body']);
                    final img = strVal(d, ['image', 'mediaUrl']);
                    return t.isNotEmpty || img.isNotEmpty;
                  }).toList();
                  docs.sort((a, b) {
                    final da = docMap(a);
                    final db = docMap(b);
                    final ma = toEpochMs(da['createdAt']) > 0
                        ? toEpochMs(da['createdAt'])
                        : toEpochMs(da['clientTs']);
                    final mb = toEpochMs(db['createdAt']) > 0
                        ? toEpochMs(db['createdAt'])
                        : toEpochMs(db['clientTs']);
                    return ma.compareTo(mb);
                  });
                  return ListView.builder(
                    padding: const EdgeInsets.all(12),
                    itemCount: docs.length,
                    itemBuilder: (context, i) {
                      final d = docMap(docs[i]);
                      final author = strVal(d, ['authorId', 'senderId']);
                      final me = author == widget.myUid;
                      final text = strVal(d, ['text', 'message', 'body']);
                      final img = strVal(d, ['image', 'mediaUrl']);
                      final tStr = fmtTime(d['createdAt'], d['clientTs']);
                      return Align(
                        alignment:
                            me ? Alignment.centerRight : Alignment.centerLeft,
                        child: Container(
                          constraints: BoxConstraints(
                              maxWidth:
                                  MediaQuery.of(context).size.width * 0.78),
                          margin: const EdgeInsets.only(bottom: 8),
                          padding: const EdgeInsets.symmetric(
                              horizontal: 13, vertical: 9),
                          decoration: BoxDecoration(
                            gradient: me
                                ? const LinearGradient(colors: [
                                    Color(0xFF4F46E5),
                                    Color(0xFF7C3AED),
                                  ])
                                : null,
                            color: me ? null : const Color(0x1EFFFFFF),
                            borderRadius: BorderRadius.only(
                              topLeft: const Radius.circular(18),
                              topRight: const Radius.circular(18),
                              bottomLeft: Radius.circular(me ? 18 : 4),
                              bottomRight: Radius.circular(me ? 4 : 18),
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              if (img.isNotEmpty)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(12),
                                  child: smartImage(img, height: 220),
                                ),
                              if (text.isNotEmpty)
                                Padding(
                                  padding: EdgeInsets.only(
                                      top: img.isNotEmpty ? 6 : 0),
                                  child: Text(text,
                                      style: const TextStyle(fontSize: 15)),
                                ),
                              const SizedBox(height: 3),
                              Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(tStr,
                                      style: const TextStyle(
                                          fontSize: 10,
                                          color: Color(0xBBFFFFFF))),
                                  if (me) ...[
                                    const SizedBox(width: 4),
                                    const Icon(Icons.done_all,
                                        size: 14, color: Color(0xFF4ADE80)),
                                  ],
                                ],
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
            Padding(
              padding: const EdgeInsets.fromLTRB(10, 6, 10, 10),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _ctrl,
                      decoration: InputDecoration(
                        hintText: 'Message...',
                        filled: true,
                        fillColor: const Color(0x16FFFFFF),
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 18, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(26),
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
          ],
        ),
      ),
    );
  }
}
