import 'package:flutter/material.dart';

void main() => runApp(const TalkizyApp());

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

  BoxDecoration _glass({double radius = 18}) {
    return BoxDecoration(
      color: const Color(0x14FFFFFF),
      borderRadius: BorderRadius.circular(radius),
      border: Border.all(color: const Color(0x24FFFFFF)),
    );
  }

  Widget _homeTab() {
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: _glass(),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Talkizy Phase 1 Live',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 6),
              Text(
                'Native Flutter build ready — smooth dark glass shell.',
                style: TextStyle(color: Color(0xFFB8C2D6)),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        for (int i = 1; i <= 2; i++)
          Container(
            margin: const EdgeInsets.only(bottom: 14),
            padding: const EdgeInsets.all(16),
            decoration: _glass(),
            child: Row(
              children: [
                const CircleAvatar(
                  backgroundColor: Color(0xFF6366F1),
                  child: Icon(Icons.bolt, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Official Talkizy Channel #$i — Phase 3 auto-feed ready',
                    style: const TextStyle(fontSize: 15),
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _chatsTab() {
    const items = [
      ('Saathi AI', 'Ready to help anytime', true),
      ('Talkizy Team', 'Welcome to Talkizy native!', true),
      ('Sample Chat', 'Messages sync in Phase 2', false),
    ];
    return ListView.separated(
      padding: const EdgeInsets.all(16),
      itemCount: items.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, i) {
        final item = items[i];
        return Container(
          padding: const EdgeInsets.all(14),
          decoration: _glass(radius: 16),
          child: Row(
            children: [
              const CircleAvatar(
                backgroundColor: Color(0xFF06B6D4),
                child: Icon(Icons.person, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.$1,
                        style: const TextStyle(
                            fontWeight: FontWeight.w600, fontSize: 15)),
                    Text(item.$2,
                        style: const TextStyle(
                            color: Color(0xFFA7B3C9), fontSize: 13)),
                  ],
                ),
              ),
              Icon(
                Icons.done_all,
                size: 18,
                color: item.$3
                    ? const Color(0xFF4ADE80)
                    : const Color(0x88FFFFFF),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _reelsTab() {
    return Center(
      child: Container(
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.all(28),
        decoration: _glass(radius: 24),
        child: const Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.play_circle_fill, size: 64, color: Color(0xFF06B6D4)),
            SizedBox(height: 12),
            Text('Talkizy Reels',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
            SizedBox(height: 6),
            Text('Smooth vertical video feed coming in Phase 3.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Color(0xFFB8C2D6))),
          ],
        ),
      ),
    );
  }

  Widget _profileTab() {
    return Center(
      child: Container(
        margin: const EdgeInsets.all(20),
        padding: const EdgeInsets.all(24),
        decoration: _glass(radius: 22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircleAvatar(
              radius: 36,
              backgroundColor: Color(0xFF6366F1),
              child: Icon(Icons.person, size: 38, color: Colors.white),
            ),
            const SizedBox(height: 12),
            const Text('Talkizy User',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold)),
            const Text('com.talkizy.app',
                style: TextStyle(color: Color(0xFF94A3B8))),
            const SizedBox(height: 18),
            FilledButton.icon(
              onPressed: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Test Notification wired in Phase 2!'),
                  ),
                );
              },
              icon: const Icon(Icons.notifications_active),
              label: const Text('Test Notification'),
            ),
          ],
        ),
      ),
    );
  }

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
