import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:cloud_firestore/cloud_firestore.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
      final bytes = base64Decode(src.split(',').last);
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
        backgroundImage: MemoryImage(base64Decode(photo.split(',').last)),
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

String fmtTime(dynamic createdAt, dynamic clientTs) {
  DateTime? dt;
  if (createdAt is Timestamp) {
    dt = createdAt.toDate();
  } else if (clientTs is num && clientTs > 0) {
    dt = DateTime.fromMillisecondsSinceEpoch(clientTs.toInt());
  }
  if (dt == null) return '';
  final h = dt.hour % 12 == 0 ? 12 : dt.hour % 12;
  final m = dt.minute.toString().padLeft(2, '0');
  final ap = dt.hour >= 12 ? 'PM' : 'AM';
  return '$h:$m$ap';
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
  String _search = '';

  Future<void> _toggleLike(String postId, List likes) async {
    final uid = widget.user.uid;
    final ref = FirebaseFirestore.instance.collection('posts').doc(postId);
    if (likes.contains(uid)) {
      await ref.update({'likes': FieldValue.arrayRemove([uid])});
    } else {
      await ref.update({'likes': FieldValue.arrayUnion([uid])});
    }
  }

  Widget _homeTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .limit(40)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final all = List.of(snap.data!.docs);
        all.sort((a, b) {
          final ta = docMap(a)['createdAt'] as Timestamp?;
          final tb = docMap(b)['createdAt'] as Timestamp?;
          return (tb?.millisecondsSinceEpoch ?? 0)
              .compareTo(ta?.millisecondsSinceEpoch ?? 0);
        });
        final stories = all
            .where((d) => docMap(d)['type'] == 'story')
            .toList();
        final feed = all
            .where((d) => docMap(d)['type'] != 'story')
            .toList();

        return ListView(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 20),
          children: [
            if (stories.isNotEmpty) ...[
              SizedBox(
                height: 146,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  itemCount: stories.length,
                  separatorBuilder: (_, __) => const SizedBox(width: 10),
                  itemBuilder: (context, i) {
                    final sd = docMap(stories[i]);
                    final sName = strVal(sd, ['authorName', 'name'], 'Story');
                    final sImg = strVal(sd, ['image', 'photoURL']);
                    return Container(
                      width: 98,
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
                            if (sImg.isNotEmpty) smartImage(sImg, height: 142),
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
                                        fontSize: 11,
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
              const SizedBox(height: 14),
            ],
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
    final likes = (d['likes'] is List) ? List.of(d['likes'] as List) : [];
    final comments = (d['comments'] is List) ? (d['comments'] as List).length : 0;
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
          if (img.isNotEmpty) smartImage(img, height: 280),
          if (videoUrl.isNotEmpty && img.isEmpty)
            Container(
              height: 180,
              width: double.infinity,
              color: const Color(0xFF0B1120),
              child: const Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(Icons.play_circle_fill,
                      size: 52, color: Color(0xFF06B6D4)),
                  SizedBox(height: 6),
                  Text('Reel Video',
                      style: TextStyle(color: Color(0xFF94A3B8))),
                ],
              ),
            ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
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
                  onPressed: () {},
                  icon: const Icon(Icons.chat_bubble_outline,
                      size: 18, color: Color(0xFFCBD5E1)),
                  label: Text('$comments',
                      style: const TextStyle(color: Color(0xFFE2E8F0))),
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
                          myName: widget.user.displayName ??
                              (widget.user.email ?? 'User').split('@').first,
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

  Widget _reelsTab() => Center(
        child: Container
