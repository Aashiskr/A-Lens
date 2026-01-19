import 'dart:async';
import 'dart:io';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:http/http.dart' as http;
import 'package:app_links/app_links.dart';
import 'package:uri_to_file/uri_to_file.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:path_provider/path_provider.dart';

void main() {
  runApp(const MaterialApp(
    debugShowCheckedModeBanner: false,
    home: AkshFileViewer(),
  ));
}

class AkshFileViewer extends StatefulWidget {
  const AkshFileViewer({super.key});

  @override
  State<AkshFileViewer> createState() => _AkshFileViewerState();
}

class _AkshFileViewerState extends State<AkshFileViewer> {
  String _status = "Tap button to pick a file";
  bool _isLoading = false;
  late AppLinks _appLinks;
  StreamSubscription<Uri>? _linkSubscription;

  @override
  void initState() {
    super.initState();
    _initDeepLinks();
  }

  @override
  void dispose() {
    _linkSubscription?.cancel();
    super.dispose();
  }

  Future<void> _initDeepLinks() async {
    _appLinks = AppLinks();

    final Uri? initialUri = await _appLinks.getInitialLink();
    if (initialUri != null) {
      Future.delayed(const Duration(milliseconds: 500), () => _handleWhatsAppUri(initialUri));
    }

    _linkSubscription = _appLinks.uriLinkStream.listen((uri) {
      _handleWhatsAppUri(uri);
    });
  }

  Future<void> _handleWhatsAppUri(Uri uri) async {
    setState(() { _status = "Importing File..."; _isLoading = true; });

    try {
      File rawFile = await toFile(uri.toString());

      // Step A: Detect Real Type (PDF vs PPT)
      Map<String, dynamic> fileInfo = await _fixFileExtension(rawFile);
      File fixedFile = fileInfo['file'];
      bool isPdf = fileInfo['isPdf'];

      // Step B: Upload
      _uploadAndShow(fixedFile.path, isPdf);

    } catch (e) {
      setState(() { _status = "Error: $e"; _isLoading = false; });
    }
  }

  Future<Map<String, dynamic>> _fixFileExtension(File file) async {
    final appDir = await getTemporaryDirectory();

    List<int> bytes = await file.openRead(0, 8).first;
    String hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join().toUpperCase();

    String ext = ".pptx";
    bool isPdf = false;

    if (hex.startsWith("25504446")) {
      ext = ".pdf";
      isPdf = true;
    } else if (hex.startsWith("504B")) {
      ext = ".pptx";
    }

    // Creating a clean filename
    String newPath = '${appDir.path}/file_${DateTime.now().millisecondsSinceEpoch}$ext';
    File newFile = await file.copy(newPath);

    return {'file': newFile, 'isPdf': isPdf};
  }

  Future<void> _pickAndViewFile() async {
    FilePickerResult? result = await FilePicker.platform.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['ppt', 'pptx', 'doc', 'docx', 'pdf'],
    );
    if (result != null && result.files.single.path != null) {
      String path = result.files.single.path!;
      bool isPdf = path.toLowerCase().endsWith(".pdf");
      _uploadAndShow(path, isPdf);
    }
  }

  // --- 🔥 TMPFILES.ORG UPLOAD (Fixes "No Extension" Issue) ---
  Future<void> _uploadAndShow(String filePath, bool isPdf) async {
    setState(() { _isLoading = true; _status = "Uploading to Server..."; });

    try {
      var request = http.MultipartRequest('POST', Uri.parse('https://tmpfiles.org/api/v1/upload'));

      request.files.add(await http.MultipartFile.fromPath(
          'file',
          filePath,
          filename: isPdf ? "document.pdf" : "presentation.pptx"
      ));

      var response = await request.send();

      if (response.statusCode == 200) {
        var respStr = await response.stream.bytesToString();
        var json = jsonDecode(respStr);
        String rawUrl = json['data']['url'];

        // 🛠️ CRITICAL TRICK: Convert to Direct Download Link
        String directUrl = rawUrl.replaceFirst("tmpfiles.org/", "tmpfiles.org/dl/");

        print("Direct URL: $directUrl");

        if (mounted) {
          setState(() { _isLoading = false; _status = "Opening..."; });

          Navigator.push(
            context,
            MaterialPageRoute(
              builder: (context) => DualEngineViewer(
                fileUrl: directUrl,
                isPdf: isPdf,
                fileName: filePath.split('/').last,
              ),
            ),
          );
        }
      } else {
        throw Exception("Server Error: ${response.statusCode}");
      }
    } catch (e) {
      setState(() {
        _isLoading = false;
        _status = "Upload Failed: $e";
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text("A-Lens"), backgroundColor: Colors.deepPurple),
      body: Center(
        child: _isLoading
            ? Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            const CircularProgressIndicator(color: Colors.deepPurple),
            const SizedBox(height: 20),
            Text(_status, textAlign: TextAlign.center, style: const TextStyle(fontWeight: FontWeight.bold)),
          ],
        )
            : Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            GestureDetector(
              onTap: _pickAndViewFile,
              child: Container(
                height: 160, width: 160,
                decoration: BoxDecoration(
                  color: Colors.deepPurple[50],
                  shape: BoxShape.circle,
                  border: Border.all(color: Colors.deepPurple, width: 2),
                ),
                child: const Icon(Icons.cloud_upload_outlined, size: 80, color: Colors.deepPurple),
              ),
            ),
            const SizedBox(height: 25),
            const Text("Tap to Pick File", style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18)),
            const SizedBox(height: 10),
            const Text("You can open any file", style: TextStyle(color: Colors.grey)),
            const SizedBox(height: 30),
            Padding(
              padding: const EdgeInsets.all(20.0),
              child: Text(_status, textAlign: TextAlign.center, style: const TextStyle(color: Colors.red)),
            ),
          ],
        ),
      ),
      // 👇 ADDED THIS SECTION FOR COPYRIGHT
      bottomNavigationBar: const Padding(
        padding: EdgeInsets.all(20.0),
        child: Text(
          "Copyright Ashish @2026",
          textAlign: TextAlign.center,
          style: TextStyle(
              color: Colors.grey,
              fontSize: 12,
              fontWeight: FontWeight.bold
          ),
        ),
      ),
    );
  }
}

// --- DUAL ENGINE VIEWER ---
class DualEngineViewer extends StatefulWidget {
  final String fileUrl;
  final String fileName;
  final bool isPdf;

  const DualEngineViewer({
    super.key,
    required this.fileUrl,
    required this.fileName,
    required this.isPdf
  });

  @override
  State<DualEngineViewer> createState() => _DualEngineViewerState();
}

class _DualEngineViewerState extends State<DualEngineViewer> {
  late WebViewController _controller;
  late bool _useMicrosoft;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    // ✅ Logic: PDF -> Google, PPT -> Microsoft
    _useMicrosoft = !widget.isPdf;
    _initWebView();
  }

  void _initWebView() {
    setState(() { _loading = true; });

    // Safety Encoding
    String encodedUrl = Uri.encodeComponent(widget.fileUrl);
    String viewerUrl;

    if (_useMicrosoft) {
      viewerUrl = "https://view.officeapps.live.com/op/view.aspx?src=$encodedUrl";
    } else {
      viewerUrl = "https://docs.google.com/viewer?url=$encodedUrl&embedded=true";
    }

    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setNavigationDelegate(
        NavigationDelegate(
          onPageFinished: (url) {
            if(mounted) setState(() => _loading = false);
          },
        ),
      )
      ..loadRequest(Uri.parse(viewerUrl));
  }

  void _switchEngine() {
    setState(() { _useMicrosoft = !_useMicrosoft; });
    _initWebView();
  }

  void _openInBrowser() {
    launchUrl(Uri.parse(widget.fileUrl), mode: LaunchMode.externalApplication);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.fileName, style: const TextStyle(fontSize: 14)),
        backgroundColor: Colors.black,
        actions: [
          IconButton(icon: const Icon(Icons.open_in_browser), onPressed: _openInBrowser),
        ],
      ),
      body: Stack(
        children: [
          WebViewWidget(controller: _controller),
          if (_loading) const Center(child: CircularProgressIndicator()),
        ],
      ),
      bottomNavigationBar: Container(
        color: Colors.grey[200],
        padding: const EdgeInsets.all(10),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.spaceAround,
          children: [
            const Text("Viewer Engine: ", style: TextStyle(fontWeight: FontWeight.bold)),
            ElevatedButton.icon(
              onPressed: _switchEngine,
              icon: Icon(_useMicrosoft ? Icons.window : Icons.g_mobiledata),
              label: Text(_useMicrosoft ? "Microsoft" : "Google"),
              style: ElevatedButton.styleFrom(
                  backgroundColor: _useMicrosoft ? Colors.blue : Colors.green,
                  foregroundColor: Colors.white
              ),
            ),
          ],
        ),
      ),
    );
  }
}