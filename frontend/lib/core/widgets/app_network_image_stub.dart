import 'package:flutter/painting.dart';

/// On the web the browser's HTTP cache keeps remote images, so a plain [NetworkImage] is used.
ImageProvider<Object> appNetworkImage(String url) => NetworkImage(url);
