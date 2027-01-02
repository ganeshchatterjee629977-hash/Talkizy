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

BoxDecoration glassBox({double radius = 18}) => BoxDecoration(
      color: const Color(0x14FFFFFF),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: const Color(0x24FFFFFF)),
    );

Map<String, dynamic> docMap(DocumentSnapshot doc) {
  final raw = doc.data();
  if (raw is Map<String, dynamic>) return raw;
  return <String, dynamic>{};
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
      body: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Container(
            padding: const EdgeInsets.all(22),
            decoration: glassBox(radius: 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Talkizy',
                    style:
                        TextStyle(fontSize: 28, fontWeight: FontWeight.bold)),
                const SizedBox(height: 6),
                Text(
                  _isLogin ? 'Login with your account' : 'Create new account',
                  style: const TextStyle(color: Color(0xFFB8C2D6)),
                ),
                const SizedBox(height: 18),
                TextField(
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: const InputDecoration(
                    labelText: 'Email',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _pass,
                  obscureText: true,
                  decoration: const InputDecoration(
                    labelText: 'Password',
                    border: OutlineInputBorder(),
                  ),
                ),
                if (_err != null) ...[
                  const SizedBox(height: 10),
                  Text(_err!, style: const TextStyle(color: Colors.redAccent)),
                ],
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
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

  Widget _homeTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('posts')
          .limit(20)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snap.data!.docs;
        if (docs.isEmpty) {
          return const Center(child: Text('No posts yet.'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 12),
          itemBuilder: (context, i) {
            final d = docMap(docs[i]);
            final author = (d['authorName'] ?? d['userName'] ?? d['name'] ?? 'Talkizy User').toString();
            final text = (d['text'] ?? d['caption'] ?? d['content'] ?? '').toString();
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: glassBox(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(author,
                      style: const TextStyle(
                          fontWeight: FontWeight.bold, fontSize: 15)),
                  if (text.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Text(text, style: const TextStyle(color: Color(0xFFD5DCEB))),
                  ],
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _chatsTab() {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('users')
          .limit(30)
          .snapshots(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Center(child: CircularProgressIndicator());
        }
        final docs = snap.data!.docs
            .where((doc) => doc.id != widget.user.uid)
            .toList();
        if (docs.isEmpty) {
          return const Center(child: Text('No users found yet.'));
        }
        return ListView.separated(
          padding: const EdgeInsets.all(14),
          itemCount: docs.length,
          separatorBuilder: (_, __) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            final doc = docs[i];
            final d = docMap(doc);
            final name = (d['name'] ?? d['displayName'] ?? d['username'] ?? d['email'] ?? 'User').toString();
            final bio = (d['bio'] ?? d['status'] ?? 'Tap to chat').toString();
            return InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => Navigator.push(
                context,
                MaterialPageRoute(
                  builder: (_) => ChatScreen(
                    myUid: widget.user.uid,
                    peerUid: doc.id,
                    peerName: name,
                  ),
                ),
              ),
              child: Container(
                padding: const EdgeInsets.all(14),
                decoration: glassBox(radius: 16),
                child: Row(
                  children: [
                    CircleAvatar(
                      backgroundColor: const Color(0xFF06B6D4),
                      child: Text(name.isNotEmpty ? name[0].toUpperCase() : '?'),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name,
                              style: const TextStyle(
                                  fontWeight: FontWeight.w600, fontSize: 15)),
                          Text(bio,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                  color: Color(0xFFA7B3C9), fontSize: 13)),
                        ],
                      ),
                    ),
                    const Icon(Icons.chevron_right, color: Color(0x99FFFFFF)),
                  ],
                ),
              ),
            );
          },
        );
      },
    );
  }

  Widget _reelsTab() => Center(
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(26),
          decoration: glassBox(radius: 22),
          child: const Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.play_circle_fill, size: 60, color: Color(0xFF06B6D4)),
              SizedBox(height: 10),
              Text('Talkizy Reels',
                  style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
              SizedBox(height: 6),
              Text('Native vertical Reels player coming in Phase 3.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Color(0xFFB8C2D6))),
            ],
          ),
        ),
      );

  Widget _profileTab() => Center(
        child: Container(
          margin: const EdgeInsets.all(20),
          padding: const EdgeInsets.all(24),
          decoration: glassBox(radius: 22),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircleAvatar(
                radius: 34,
                backgroundColor: Color(0xFF6366F1),
                child: Icon(Icons.person, size: 36, color: Colors.white),
              ),
              const SizedBox(height: 12),
              Text(widget.user.email ?? 'Talkizy User',
                  style: const TextStyle(
                      fontSize: 16, fontWeight: FontWeight.bold)),
              const SizedBox(height: 18),
              FilledButton.icon(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                        content: Text('Test Notification FCM ready next!')),
                  );
                },
                icon: const Icon(Icons.notifications_active),
                label: const Text('Test Notification'),
              ),
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: () => FirebaseAuth.instance.signOut(),
                icon: const Icon(Icons.logout),
                label: const Text('Logout'),
              ),
            ],
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final pages = [_homeTab(), _chatsTab(), _reelsTab(), _profileTab()];
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF060913),
        title: const Text('Talkizy',
            style: TextStyle(fontWeight: FontWeight.bold)),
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
  final String peerUid;
  final String peerName;
  const ChatScreen({
    super.key,
    required this.myUid,
    required this.peerUid,
    required this.peerName,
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
      'senderId': widget.myUid,
      'text': text,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: const Color(0xFF0B1120),
        title: Text(widget.peerName),
      ),
      body: Column(
        children: [
          Expanded(
            child: StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('dms')
                  .doc(_chatId)
                  .collection('messages')
                  .limit(50)
                  .snapshots(),
              builder: (context, snap) {
                if (!snap.hasData) {
                  return const Center(child: CircularProgressIndicator());
                }
                final docs = List.of(snap.data!.docs);
                docs.sort((a, b) {
                  final ta = docMap(a)['createdAt'] as Timestamp?;
                  final tb = docMap(b)['createdAt'] as Timestamp?;
                  final ma = ta?.millisecondsSinceEpoch ?? 0;
                  final mb = tb?.millisecondsSinceEpoch ?? 0;
                  return ma.compareTo(mb);
                });
                return ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: docs.length,
                  itemBuilder: (context, i) {
                    final d = docMap(docs[i]);
                    final me = d['senderId'] == widget.myUid;
                    final text = (d['text'] ?? '').toString();
                    return Align(
                      alignment:
                          me ? Alignment.centerRight : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 10),
                        decoration: BoxDecoration(
                          color: me
                              ? const Color(0xFF6366F1)
                              : const Color(0x1EFFFFFF),
                          borderRadius: BorderRadius.circular(16),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Flexible(child: Text(text)),
                            if (me) ...[
                              const SizedBox(width: 6),
                              const Icon(Icons.done_all,
                                  size: 15, color: Color(0xFF4ADE80)),
                            ],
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
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _ctrl,
                    decoration: const InputDecoration(
                      hintText: 'Message...',
                      border: OutlineInputBorder(),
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
    );
  }
}
