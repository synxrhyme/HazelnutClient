import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hazelnut_logic/app_dependencies.dart';
import 'package:hazelnut_logic/message_provider.dart';
import 'package:hazelnut_logic/secure_storage_service.dart';
import "package:hazelnut_ui/pages/main_screens/main_page_1.dart";
import "package:hazelnut_ui/pages/main_screens/main_page_2.dart";
import "package:hazelnut_ui/pages/main_screens/main_page_3.dart";
import 'package:hazelnut_ui/theme.dart';

class HomePage extends ConsumerStatefulWidget {
  const HomePage({super.key});

  @override
  ConsumerState<HomePage> createState() => _HomePageState();
}

class _HomePageState extends ConsumerState<HomePage> {
  final PageController pageController = PageController(
    initialPage: 0,
    keepPage: true,
  );
  int selectedIndex = 0;

  late final SecureStorageService secureStorage;
  late final MessageProvider messageProvider;

  @override
  void initState() {
    super.initState();
    secureStorage = ref.watch(appDependenciesProvider).secureStorageService;
    messageProvider = ref.watch(messageProviderProvider);

    messageProvider.loadUserId(secureStorage);
  }

  void onItemTapped(int index) {
    if (index == selectedIndex) return;
    setState(() => selectedIndex = index);
    pageController.animateToPage(
      index,
      duration: const Duration(milliseconds: 300),
      curve: Curves.easeInOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: theme.neutral.shade800,
      body: PageView(
        controller: pageController,
        physics: const NeverScrollableScrollPhysics(),
        onPageChanged: (index) => setState(() => selectedIndex = index),
        children: const [
          MainPage1(key: ValueKey("page1")),
          MainPage2(key: ValueKey("page2")),
          MainPage3(key: ValueKey("page3")),
        ],
      ),
      bottomNavigationBar: DecoratedBox(
        decoration: BoxDecoration(border: Border(top: BorderSide(color: theme.neutral.shade300!))),
        child: NavigationBar(
          selectedIndex: selectedIndex,
          onDestinationSelected: onItemTapped,
          destinations: const [
            NavigationDestination(icon: Icon(Icons.chat_bubble_outline_rounded), selectedIcon: Icon(Icons.chat_bubble_rounded), label: "Chats"),
            NavigationDestination(icon: Icon(Icons.add_rounded), label: "Erstellen"),
            NavigationDestination(icon: Icon(Icons.settings_outlined), selectedIcon: Icon(Icons.settings_rounded), label: "Einstellungen"),
          ],
        ),
      ),
    );
  }
}
