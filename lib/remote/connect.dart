import 'package:web_socket_channel/web_socket_channel.dart';

import 'endpoint.dart';

WebSocketChannel connect(Endpoint target) =>
    WebSocketChannel.connect(target.socket);
