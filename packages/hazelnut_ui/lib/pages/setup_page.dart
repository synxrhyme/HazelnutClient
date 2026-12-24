import "package:flutter/services.dart";
import "package:flutter_riverpod/flutter_riverpod.dart";
import "package:hazelnut_logic/app_dependencies.dart";
import "package:hazelnut_logic/secure_storage_service.dart";
import "package:hazelnut_ui/theme.dart";
import 'package:smooth_page_indicator/smooth_page_indicator.dart';
import 'package:flutter/material.dart';
import "package:hazelnut_ui/pages/setup_screens/setup_page_1.dart";
import "package:hazelnut_ui/pages/setup_screens/setup_page_2.dart";
import "package:hazelnut_ui/pages/setup_screens/setup_page_3.dart";

class SetupPage extends ConsumerStatefulWidget {
  const SetupPage({super.key});

  @override
  ConsumerState<SetupPage> createState() => _SetupPage();
}

class _SetupPage extends ConsumerState<SetupPage> {
  final TextEditingController usernameController = TextEditingController();
  final PageController pageController = PageController();

  late final SecureStorageService secureStorage;

  bool onLastPage = false;
  bool onFirstPage = true;

  bool nameValid = false;
  int _index = 0;

  String username = "";

  List<Color> appBarList = [
    Color(0xFF262626),
    Color(0xFF1F1F1F),
    Color(0xFF1A1A1A),
  ];

  @override
  void initState() {
    super.initState();
    secureStorage = ref.watch(appDependenciesProvider).secureStorageService;

    SystemChrome.setSystemUIOverlayStyle(
      const SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
      )
    );
  }

  @override
  void dispose() {
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).extension<CustomColors>()!;
    // Seite 2 meldet sich schon, während Seite 1 sichtbar ist: ihr Name sperrt nur Seite 2
    final canGoNextPage = _index != 1 || nameValid;

    return Scaffold(
      resizeToAvoidBottomInset: false,
      backgroundColor: theme.neutral.background,
      body: SafeArea(
        top: true,
        left: false,
        right: false,
        bottom: true,
        child: Stack(
          children: [
            PageView(
              physics: NeverScrollableScrollPhysics(),
              // Baut die Nachbarseite vorab, sonst fällt der Aufbau des Textfelds in die Animation
              allowImplicitScrolling: true,
              controller: pageController,
              onPageChanged: (index) {
                setState(() {
                  _index = index;
                  onFirstPage = (index == 0);
                  onLastPage  = (index == 2);
                });
              },
              children: [
                SetupPage1(),
                SetupPage2(
                  controller: usernameController,
                  callback: (value, name) {
                    setState(() {
                      nameValid = value;
                    });
      
                    username = name;
                  },
                  username: username,
                ),
                SetupPage3(username: username),
              ],
            ),
        
            Container(
              width: double.infinity,
              alignment: Alignment(0, 0.7),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  onFirstPage ?
            
                    SizedBox(width: 100)
            
                    :
            
                    SizedBox(
                      width: 100,
                      height: 44,
                      child: GestureDetector(
                        onTap: () => {
                          pageController.previousPage(duration: Duration(milliseconds: 250), curve: Curves.easeOut),
                        },
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: theme.neutral.shade400,
                          ),
                          child: Text("Zurück", style: TextStyle(fontWeight: FontWeight.w600, color: theme.text!))
                        ),
                      ),
                    ),  
            
                  SmoothPageIndicator(
                    controller: pageController,
                    count: 3,
                    effect: ExpandingDotsEffect(
                      dotColor:       theme.neutral.shade200!,
                      activeDotColor: theme.accent.shade400!,
                      dotHeight: 8,
                      dotWidth: 8,
                    ),  
                  ),
            
                  onLastPage ?
            
                    SizedBox(width: 100)
            
                    :
            
                    SizedBox(
                      width: 100,
                      height: 44,
                      child: GestureDetector(
                        onTap: canGoNextPage ? () {
                          if (_index == 2) secureStorage.saveToken("username", username);
                          pageController.nextPage(duration: Duration(milliseconds: 250), curve: Curves.easeOut);
                        } : null,
                        child: Container(
                          alignment: Alignment.center,
                          padding: EdgeInsets.only(top: 5, right: 10, bottom: 5, left: 10),
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(16),
                            color: canGoNextPage ? theme.accent.shade500 : theme.neutral.shade400,
                          ),
                          child: Text("Weiter", style: TextStyle(fontWeight: FontWeight.w600, color: canGoNextPage ? theme.onAccent : theme.muted))
                        ),
                      ),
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