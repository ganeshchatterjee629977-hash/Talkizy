import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    statusBarIconBrightness: Brightness.light,
    systemNavigationBarColor: Color(0xFF070B14),
    systemNavigationBarIconBrightness: Brightness.light,
  ));
  runApp(const TalkizyApp());
}

class TalkizyApp extends StatelessWidget {
  const TalkizyApp({super.key});
  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Talkizy',
      debugShowCheckedModeBanner: false,
      themeMode: ThemeMode.dark,
      darkTheme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF070B14),
        colorScheme: const ColorScheme.dark(
          primary: Color(0xFF6366F1),
          secondary: Color(0xFF22D3EE),
          surface: Color(0xFF0E1628),
        ),
      ),
      home: const TalkizyShell(),
    );
  }
}

class TalkizyShell extends StatefulWidget {
  const TalkizyShell({super.key});
  @override
  State<TalkizyShell> createState() => _TalkizyShellState();
}

class _TalkizyShellState extends State<TalkizyShell> {
  int _tab = 0;
  int _feedTab = 0;
  final Set<int> _liked = {};

  void _msg(String text) {
    ScaffoldMessenger.of(context).hideCurrentSnackBar();
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(text, style: const TextStyle(color: Colors.white)),
      backgroundColor: const Color(0xFF162038),
      behavior: SnackBarBehavior.floating,
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 90),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      duration: const Duration(seconds: 2),
    ));
  }

  @override
  Widget build(BuildContext context) {
    final pages = [_home(), _reels(), _chats(), _profile()];
    return Scaffold(
      extendBody: true,
      body: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF0A0F24), Color(0xFF070B14), Color(0xFF0B1426)],
          ),
        ),
        child: SafeArea(bottom: false, child: IndexedStack(index: _tab, children: pages)),
      ),
      bottomNavigationBar: _dock(),
    );
  }

  Widget _home() {
    const stories = ['Your Story', 'Talkizy', 'Comedy', 'Tech', 'AI Fun', 'Travel'];
    return ListView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 110),
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: Row(children: [
            const Text('Talkizy', style: TextStyle(fontSize: 25, fontWeight: FontWeight.w800, color: Colors.white)),
            const SizedBox(width: 6),
            Container(
              width: 8, height: 8,
              decoration: const BoxDecoration(shape: BoxShape.circle, gradient: LinearGradient(colors: [Color(0xFF818CF8), Color(0xFF22D3EE)])),
            ),
            const Spacer(),
            IconButton(onPressed: () => _msg('Search — Phase 2 me live hoga'), icon: const Icon(Icons.search_rounded, color: Colors.white)),
            IconButton(onPressed: () => setState(() => _tab = 2), icon: const Icon(Icons.chat_bubble_outline_rounded, color: Colors.white)),
            IconButton(onPressed: () => _msg('FCM Push — Phase 2 me live hoga'), icon: const Icon(Icons.notifications_none_rounded, color: Colors.white)),
          ]),
        ),
        SizedBox(
          height: 126,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            physics: const BouncingScrollPhysics(),
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: stories.length,
            separatorBuilder: (_, __) => const SizedBox(width: 10),
            itemBuilder: (_, i) => Container(
              width: 88,
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(20),
                gradient: LinearGradient(colors: i == 0 ? [Colors.white24, Colors.white10] : [const Color(0xFF818CF8), const Color(0xFF22D3EE)]),
              ),
              child: Container(
                padding: const EdgeInsets.all(8),
                decoration: BoxDecoration(borderRadius: BorderRadius.circular(18), color: const Color(0xFF0E1628)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.spaceBetween, children: [
                  CircleAvatar(
                    radius: 15,
                    backgroundColor: i == 0 ? const Color(0xFF6366F1) : const Color(0xFF0891B2),
                    child: Icon(i == 0 ? Icons.add_rounded : Icons.person_rounded, size: 17, color: Colors.white),
                  ),
                  Text(stories[i], maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: Colors.white)),
                ]),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
          child: Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: Colors.white10, borderRadius: BorderRadius.circular(18)),
            child: Row(children: [
              for (int i = 0; i < 2; i++)
                Expanded(
                  child: GestureDetector(
                    onTap: () => setState(() => _feedTab = i),
                    child: Container(
                      padding: const EdgeInsets.symmetric(vertical: 9),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(14),
                        gradient: _feedTab == i ? const LinearGradient(colors: [Color(0xFF6366F1), Color(0xFF06B6D4)]) : null,
                      ),
                      alignment: Alignment.center,
                      child: Text(i == 0 ? 'For You' : 'Following', style: TextStyle(color: _feedTab == i ? Colors.white : Colors.white60, fontWeight: FontWeight.w700, fontSize: 13)),
                    ),
                  ),
                ),
            ]),
          ),
        ),
        for (int i = 0; i < 2; i++)
          Container(
            margin: const EdgeInsets.fromLTRB(16, 0, 16, 14),
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: const Color(0x10FFFFFF),
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: Colors.white12),
            ),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const CircleAvatar(radius: 19, backgroundColor: Color(0xFF6366F1), child: Icon(Icons.bolt_rounded, color: Colors.white, size: 19)),
                const SizedBox(width: 10),
                Text(i == 0 ? 'Talkizy Official' : 'Talkizy Comedy', style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 14.5)),
                const SizedBox(width: 4),
                const Icon(Icons.verified_rounded, color: Color(0xFF38BDF8), size: 15),
              ]),
              const SizedBox(height: 10),
              Text(
                i == 0
                    ? 'Talkizy Flutter Phase 1 live! Smooth native 60/120 FPS UI without WebView lag.'
                    : 'Phase 2 me Firebase Login, Chats, 3-state ticks, Push aur Saathi AI connect honge!',
                style: const TextStyle(color: Color(0xFFE2E8F0), fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 12),
              Container(
                height: 150,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(18),
                  gradient: LinearGradient(colors: i == 0 ? [const Color(0xFF1E1B4B), const Color(0xFF0E7490)] : [const Color(0xFF312E81), const Color(0xFF701A75)]),
                ),
                child: const Center(child: Text('Native Flutter · 60/120 FPS', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700))),
              ),
              const SizedBox(height: 10),
              Row(children: [
                TextButton.icon(
                  onPressed: () => setState(() => _liked.contains(i) ? _liked.remove(i) : _liked.add(i)),
                  icon: Icon(_liked.contains(i) ? Icons.favorite_rounded : Icons.favorite_border_rounded, color: _liked.contains(i) ? const Color(0xFFFB7185) : Colors.white70, size: 19),
                  label: Text('${(i == 0 ? 128 : 86) + (_liked.contains(i) ? 1 : 0)}', style: const TextStyle(color: Colors.white70)),
                ),
                TextButton.icon(
                  onPressed: () => _msg('Comments — Phase 2'),
                  icon: const Icon(Icons.mode_comment_outlined, color: Colors.white70, size: 18),
                  label: const Text('24', style: TextStyle(color: Colors.white70)),
                ),
              ]),
            ]),
          ),
      ],
    );
  }

  Widget _reels() => const Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.play_circle_fill_rounded, size: 68, color: Color(0xFF22D3EE)),
          SizedBox(height: 12),
          Text('Talkizy Reels', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w800, color: Colors.white)),
          SizedBox(height: 6),
          Text('Phase 3: Native Video Player + Official Channels', style: TextStyle(color: Colors.white60, fontSize: 13)),
        ]),
      );

  Widget _chats() => ListView(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 110),
        children: [
          const Text('Chats', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Colors.white)),
          const SizedBox(height: 14),
          ListTile(
            tileColor: const Color(0x10FFFFFF),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            onTap: () => _msg('Saathi AI — Phase 2'),
            leading: const CircleAvatar(backgroundColor: Color(0xFF6366F1), child: Icon(Icons.auto_awesome_rounded, color: Colors.white)),
            title: const Text('Saathi AI', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            subtitle: const Text('Instant Hinglish AI Assistant', style: TextStyle(color: Colors.white60, fontSize: 12)),
          ),
          const SizedBox(height: 10),
          ListTile(
            tileColor: const Color(0x10FFFFFF),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            onTap: () => _msg('Global Live Chat — Phase 2'),
            leading: const CircleAvatar(backgroundColor: Color(0xFF06B6D4), child: Icon(Icons.groups_rounded, color: Colors.white)),
            title: const Text('Global Live Chat', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700)),
            subtitle: const Text('Sabke saath ek saath baat karo', style: TextStyle(color: Colors.white60, fontSize: 12)),
          ),
        ],
      );

  Widget _profile() => ListView(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 110),
        children: [
          const Center(child: CircleAvatar(radius: 42, backgroundColor: Color(0xFF6366F1), child: Icon(Icons.person_rounded, size: 42, color: Colors.white))),
          const SizedBox(height: 12),
          const Center(child: Text('Talkizy Creator', style: TextStyle(color: Colors.white, fontSize: 20, fontWeight: FontWeight.w800))),
          const Center(child: Text('com.talkizy.app · v1.0.0', style: TextStyle(color: Color(0xFF22D3EE), fontSize: 12))),
          const SizedBox(height: 20),
          ListTile(
            tileColor: const Color(0x10FFFFFF),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
            onTap: () => _msg('Test Notification — Phase 2 me FCM connect hoga!'),
            leading: const Icon(Icons.notifications_active_rounded, color: Color(0xFF22D3EE)),
            title: const Text('Test Notification', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w600)),
            trailing: const Text('Tap to test', style: TextStyle(color: Color(0xFF67E8F9), fontSize: 11.5, fontWeight: FontWeight.w700)),
          ),
        ],
      );

  Widget _dock() => SafeArea(
        top: false,
        child: Container(
          margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration
