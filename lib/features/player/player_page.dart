import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import '../../core/models.dart';
import '../../core/net.dart';
import '../../core/sources.dart';
import '../../core/store.dart';
import '../../theme.dart';

class PlayerPage extends StatefulWidget {
  final VideoItem item;
  final List<PlayLine> lines;
  final int lineIndex;
  final int episodeIndex;
  final int resumePositionMs;

  const PlayerPage({
    super.key,
    required this.item,
    required this.lines,
    required this.lineIndex,
    required this.episodeIndex,
    this.resumePositionMs = 0,
  });

  @override
  State<PlayerPage> createState() => _PlayerPageState();
}

class _PlayerPageState extends State<PlayerPage> {
  late final Player _player;
  late final VideoController _controller;
  final List<StreamSubscription> _subs = [];

  late int _lineIdx = widget.lineIndex;
  late int _epIdx = widget.episodeIndex;

  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _buffering = true;
  bool _controlsVisible = true;
  bool _locked = false;
  bool _muted = false;
  double _volume = 100;
  double _speedBps = 0;
  int _bufferSecs = 0;
  bool _refererTried = false;
  String? _error;

  Timer? _hideTimer;
  Timer? _saveTimer;
  Timer? _speedTimer;

  double get _speed => Store.I.speed;

  PlayLine get _line => widget.lines[_lineIdx.clamp(0, widget.lines.length - 1)];
  Episode get _episode => _line.episodes[_epIdx.clamp(0, _line.episodes.length - 1)];

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    SystemChrome.setPreferredOrientations([
      DeviceOrientation.landscapeLeft,
      DeviceOrientation.landscapeRight,
      DeviceOrientation.portraitUp,
    ]);

    _player = Player(
      configuration: const PlayerConfiguration(
        title: '安徒生',
        logLevel: MPVLogLevel.error,
        bufferSize: 32 * 1024 * 1024,
      ),
    );
    _controller = VideoController(_player);
    try {
      (_player.platform as dynamic).setProperty('tls-verify', 'no');
    } catch (_) {}

    _subs.addAll([
      _player.stream.position.listen((p) {
        if (!mounted) return;
        setState(() => _position = p);
      }),
      _player.stream.duration.listen((d) {
        if (!mounted) return;
        setState(() => _duration = d);
      }),
      _player.stream.playing.listen((v) {
        if (!mounted) return;
        setState(() => _playing = v);
        if (v) _scheduleHide();
      }),
      _player.stream.buffering.listen((v) {
        if (!mounted) return;
        setState(() => _buffering = v);
      }),
      _player.stream.completed.listen((v) {
        if (v && mounted) _onCompleted();
      }),
      _player.stream.error.listen((e) {
        if (!mounted) return;
        setState(() => _error = '$e');
      }),
    ]);

    _saveTimer = Timer.periodic(const Duration(seconds: 5), (_) => _saveProgress());
    _speedTimer = Timer.periodic(const Duration(seconds: 1), (_) => _pollBuffer());
    _open(seekMs: widget.resumePositionMs);
  }

  @override
  void dispose() {
    _saveProgress();
    _hideTimer?.cancel();
    _saveTimer?.cancel();
    _speedTimer?.cancel();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    WakelockPlus.disable();
    SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    super.dispose();
  }

  Future<void> _pollBuffer() async {
    if (!mounted) return;
    int secs = 0;
    double bps = 0;
    try {
      secs = _player.state.buffer.inSeconds;
    } catch (_) {}
    try {
      final raw = await (_player.platform as dynamic).getProperty('cache-speed');
      bps = double.tryParse('$raw') ?? 0;
    } catch (_) {}
    if (mounted && (secs != _bufferSecs || bps != _speedBps)) {
      setState(() {
        _bufferSecs = secs;
        _speedBps = bps;
      });
    }
  }

  String _fmtSpeed(double bps) {
    if (bps <= 0) return '';
    if (bps >= 1024 * 1024) return '${(bps / 1024 / 1024).toStringAsFixed(1)} MB/s';
    if (bps >= 1024) return '${(bps / 1024).toStringAsFixed(0)} KB/s';
    return '${bps.toStringAsFixed(0)} B/s';
  }

  String _refererOfCurrentLine() {
    final site = SourceRepo.I.byKey(_line.siteKey);
    return site == null ? '' : Net.refererOf(site.api);
  }

  String _friendlyError(Object e) {
    final s = e.toString();
    if (s.contains('403')) return '源站拒绝了这次请求（403），换条线路试试';
    if (s.contains('404')) return '这个地址已经失效了（404）';
    if (s.toLowerCase().contains('timeout') || s.contains('timed out')) return '连接超时，源站可能限流或挂了';
    if (s.contains('certificate')) return '证书校验失败，换条线路试试';
    final short = s.replaceAll(RegExp(r'https?://\S+'), '播放地址');
    return short.length > 100 ? '${short.substring(0, 100)}…' : short;
  }

  Future<void> _open({int seekMs = 0, bool autoPlay = true, bool withReferer = false}) async {
    final ep = _episode;
    if (ep.url.isEmpty) {
      setState(() => _error = '这一集没有播放地址');
      return;
    }
    if (!isDirectPlayUrl(ep.url)) {
      setState(() => _error = '这个源给的是网页播放地址，mpv 播不了。\n换个线路或换个源试试。');
      return;
    }
    setState(() {
      _error = null;
      _buffering = true;
      _position = Duration.zero;
      _duration = Duration.zero;
    });

    try {
      final referer = withReferer ? _refererOfCurrentLine() : '';
      await _player.open(
        Media(
          ep.url,
          httpHeaders: {
            'User-Agent': kAndroidUA,
            'Accept': '*/*',
            if (referer.isNotEmpty) 'Referer': referer,
          },
        ),
        play: autoPlay,
      );
      await _player.setRate(_speed);
      if (seekMs > 0) {
        await _player.seek(Duration(milliseconds: seekMs));
      }
      _saveProgress();
    } catch (e) {
      if (!mounted) return;
      if (!withReferer && !_refererTried) {
        _refererTried = true;
        await _open(seekMs: seekMs, autoPlay: autoPlay, withReferer: true);
        return;
      }
      setState(() => _error = _friendlyError(e));
    }
  }

  Future<void> _nextLine() async {
    if (widget.lines.length <= 1) return;
    var next = _lineIdx + 1;
    if (next >= widget.lines.length) next = 0;
    final keep = _epIdx;
    setState(() {
      _lineIdx = next;
      _epIdx = keep.clamp(0, widget.lines[next].episodes.length - 1);
      _error = null;
      _refererTried = false;
    });
    await _open();
  }

  void _onCompleted() {
    if (!Store.I.autoNext) {
      setState(() => _controlsVisible = true);
      return;
    }
    if (_epIdx + 1 < _line.episodes.length) {
      _playEpisode(_epIdx + 1);
    } else {
      setState(() => _controlsVisible = true);
    }
  }

  Future<void> _playEpisode(int idx) async {
    setState(() {
      _epIdx = idx.clamp(0, _line.episodes.length - 1);
      _refererTried = false;
    });
    await _open();
    _saveProgress();
  }

  Future<void> _switchLine(int idx) async {
    if (idx == _lineIdx) return;
    final keep = _epIdx;
    setState(() {
      _lineIdx = idx;
      _epIdx = keep.clamp(0, widget.lines[idx].episodes.length - 1);
      _refererTried = false;
    });
    await _open();
    _saveProgress();
  }

  void _saveProgress() {
    if (!Store.I.rememberPosition) return;
    if (_position.inSeconds <= 3 || _episode.url.isEmpty) return;
    Store.I.upsertHistory(HistoryEntry(
      siteKey: _line.siteKey,
      siteName: _line.siteName,
      videoId: widget.item.id,
      name: widget.item.name,
      pic: widget.item.pic,
      lineIndex: _lineIdx,
      episodeIndex: _epIdx,
      episodeName: _episode.title,
      positionMs: _position.inMilliseconds,
      durationMs: _duration.inMilliseconds,
      updatedAt: DateTime.now().millisecondsSinceEpoch,
      videoKey: widget.item.videoKey,
      year: widget.item.year,
    ));
  }

  void _toggleControls() {
    setState(() => _controlsVisible = !_controlsVisible);
    if (_controlsVisible) _scheduleHide();
  }

  void _scheduleHide() {
    _hideTimer?.cancel();
    if (!_playing) return;
    _hideTimer = Timer(const Duration(seconds: 4), () {
      if (mounted && _playing && !_locked) setState(() => _controlsVisible = false);
    });
  }

  String _fmt(Duration d) {
    final h = d.inHours;
    final m = d.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = d.inSeconds.remainder(60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  @override
  Widget build(BuildContext context) {
    return PopScope(
      canPop: true,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) _saveProgress();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          children: [
            Positioned.fill(
              child: Center(
                child: Video(
                  controller: _controller,
                  controls: NoVideoControls,
                ),
              ),
            ),
            Positioned.fill(
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: _toggleControls,
                onDoubleTap: () => _player.seek(_position + const Duration(seconds: 10)),
                child: const SizedBox.expand(),
              ),
            ),
            if (_buffering && _error == null)
              Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const CircularProgressIndicator(color: AppTheme.gold, strokeWidth: 2.4),
                    const SizedBox(height: 12),
                    Text(
                      [
                        if (_bufferSecs > 0) '缓冲 $_bufferSecs s',
                        if (_fmtSpeed(_speedBps).isNotEmpty) _fmtSpeed(_speedBps),
                      ].join(' · '),
                      style: const TextStyle(color: Colors.white70, fontSize: 11.5),
                    ),
                  ],
                ),
              ),
            if (_error != null) _errorView(),
            Positioned.fill(
              child: AnimatedOpacity(
                opacity: _controlsVisible ? 1 : 0,
                duration: const Duration(milliseconds: 220),
                child: IgnorePointer(
                  ignoring: !_controlsVisible,
                  child: Stack(children: [_topBar(), _bottomBar(), if (_playing == false && _buffering == false) _pauseHint()]),
                ),
              ),
            ),
            if (_locked) Positioned.fill(child: _unlockButton()),
          ],
        ),
      ),
    );
  }

  Widget _errorView() {
    return Container(
      color: Colors.black.withValues(alpha: 0.72),
      alignment: Alignment.center,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.error_outline, color: AppTheme.danger, size: 36),
          const SizedBox(height: 10),
          const Text('这一路播不了', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600)),
          const SizedBox(height: 4),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 40),
            child: Text(
              _error!,
              maxLines: 3,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: const TextStyle(color: AppTheme.textDim, fontSize: 11),
            ),
          ),
          const SizedBox(height: 16),
          Wrap(
            alignment: WrapAlignment.center,
            spacing: 10,
            runSpacing: 8,
            children: [
              OutlinedButton(
                onPressed: () {
                  setState(() {
                    _error = null;
                    _refererTried = false;
                  });
                  _open(seekMs: _position.inMilliseconds);
                },
                child: const Text('重试'),
              ),
              if (widget.lines.length > 1)
                OutlinedButton(
                  onPressed: _nextLine,
                  child: const Text('换线路'),
                ),
              FilledButton(
                style: FilledButton.styleFrom(backgroundColor: AppTheme.gold, foregroundColor: Colors.black),
                onPressed: _epIdx + 1 < _line.episodes.length ? () => _playEpisode(_epIdx + 1) : null,
                child: const Text('下一集'),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _topBar() {
    return SafeArea(
      child: Align(
        alignment: Alignment.topCenter,
        child: Container(
          padding: const EdgeInsets.fromLTRB(6, 4, 12, 18),
          decoration: const BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [Color(0xCC000000), Colors.transparent],
            ),
          ),
          child: Row(
            children: [
              IconButton(
                onPressed: () => Navigator.of(context).maybePop(),
                icon: const Icon(Icons.arrow_back_ios_new, color: Colors.white, size: 20),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      widget.item.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15, color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                    Text(
                      '${_episode.title} · ${_line.name}',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 11, color: AppTheme.textDim),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: '锁定',
                onPressed: () => setState(() {
                  _locked = true;
                  _controlsVisible = false;
                }),
                icon: const Icon(Icons.lock_outline, color: Colors.white70, size: 20),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _bottomBar() {
    final max = _duration.inMilliseconds.toDouble();
    final value = _position.inMilliseconds.toDouble().clamp(0.0, max <= 0 ? 1.0 : max).toDouble();

    return Align(
      alignment: Alignment.bottomCenter,
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 24, 12, 6),
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.bottomCenter,
            end: Alignment.topCenter,
            colors: [Color(0xDD000000), Colors.transparent],
          ),
        ),
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Text(_fmt(_position), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                  Expanded(
                    child: SliderTheme(
                      data: SliderThemeData(
                        trackHeight: 2.6,
                        thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                        overlayShape: const RoundSliderOverlayShape(overlayRadius: 14),
                        activeTrackColor: AppTheme.gold,
                        inactiveTrackColor: Colors.white24,
                        thumbColor: AppTheme.gold,
                      ),
                      child: Slider(
                        min: 0,
                        max: max <= 0 ? 1 : max,
                        value: max <= 0 ? 0 : value,
                        onChanged: max <= 0 ? null : (v) => setState(() => _position = Duration(milliseconds: v.round())),
                        onChangeEnd: max <= 0 ? null : (v) => _player.seek(Duration(milliseconds: v.round())),
                      ),
                    ),
                  ),
                  Text(_fmt(_duration), style: const TextStyle(color: Colors.white70, fontSize: 11)),
                ],
              ),
              SizedBox(
                height: 46,
                child: Row(
                  children: [
                    IconButton(
                      onPressed: () => _player.playOrPause(),
                      icon: Icon(_playing ? Icons.pause_rounded : Icons.play_arrow_rounded, color: Colors.white, size: 30),
                    ),
                    IconButton(
                      onPressed: _epIdx + 1 < _line.episodes.length ? () => _playEpisode(_epIdx + 1) : null,
                      icon: Icon(
                        Icons.skip_next_rounded,
                        color: _epIdx + 1 < _line.episodes.length ? Colors.white : Colors.white24,
                        size: 24,
                      ),
                    ),
                    IconButton(
                      onPressed: () {
                        setState(() => _muted = !_muted);
                        _player.setVolume(_muted ? 0 : _volume);
                      },
                      icon: Icon(_muted ? Icons.volume_off_rounded : Icons.volume_up_rounded, color: Colors.white70, size: 20),
                    ),
                    SizedBox(
                      width: 84,
                      child: SliderTheme(
                        data: SliderThemeData(
                          trackHeight: 2,
                          thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 5),
                          overlayShape: const RoundSliderOverlayShape(overlayRadius: 10),
                          activeTrackColor: Colors.white70,
                          inactiveTrackColor: Colors.white24,
                          thumbColor: Colors.white,
                        ),
                        child: Slider(
                          min: 0,
                          max: 100,
                          value: _muted ? 0 : _volume,
                          onChanged: (v) {
                            setState(() {
                              _volume = v;
                              _muted = v == 0;
                            });
                            _player.setVolume(v);
                          },
                        ),
                      ),
                    ),
                    const Spacer(),
                    TextButton(
                      onPressed: _showSpeedSheet,
                      child: Text(
                        _speed == _speed.roundToDouble() ? '${_speed.toInt()}x' : '${_speed}x',
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                      ),
                    ),
                    TextButton(
                      onPressed: _showEpisodeSheet,
                      child: const Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('选集', style: TextStyle(color: Colors.white, fontSize: 13)),
                          Icon(Icons.keyboard_arrow_up, color: Colors.white, size: 18),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _pauseHint() {
    return Center(
      child: IconButton(
        iconSize: 64,
        onPressed: () => _player.play(),
        icon: Icon(Icons.play_circle_fill, color: Colors.white.withValues(alpha: 0.85)),
      ),
    );
  }

  Widget _unlockButton() {
    return SafeArea(
      child: Align(
        alignment: Alignment.centerRight,
        child: Padding(
          padding: const EdgeInsets.only(right: 10),
          child: IconButton(
            onPressed: () => setState(() => _locked = false),
            icon: const Icon(Icons.lock_open, color: Colors.white70, size: 22),
          ),
        ),
      ),
    );
  }

  void _showSpeedSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (_) {
        const speeds = [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0];
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Padding(padding: EdgeInsets.all(14), child: Text('播放速度', style: TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600))),
              ...speeds.map((s) => ListTile(
                    dense: true,
                    title: Text(s == 1.0 ? '1.0x（正常）' : '${s}x'),
                    trailing: _speed == s ? const Icon(Icons.check, color: AppTheme.gold, size: 18) : null,
                    onTap: () async {
                      await _player.setRate(s);
                      await Store.I.setSpeed(s);
                      if (mounted) setState(() {});
                      if (mounted) Navigator.of(context).pop();
                    },
                  )),
            ],
          ),
        );
      },
    );
  }

  void _showEpisodeSheet() {
    showModalBottomSheet<void>(
      context: context,
      backgroundColor: AppTheme.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
      builder: (ctx) {
        return StatefulBuilder(builder: (ctx, setSheet) {
          final line = widget.lines[_lineIdx.clamp(0, widget.lines.length - 1)];
          return SizedBox(
            height: MediaQuery.of(ctx).size.height * 0.6,
            child: SafeArea(
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 6),
                    child: Row(
                      children: [
                        const Text('选集', style: TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700)),
                        const Spacer(),
                        Text('${_epIdx + 1}/${line.episodes.length}', style: const TextStyle(color: AppTheme.textDim, fontSize: 12)),
                      ],
                    ),
                  ),
                  if (widget.lines.length > 1)
                    SizedBox(
                      height: 40,
                      child: ListView.builder(
                        scrollDirection: Axis.horizontal,
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        itemCount: widget.lines.length,
                        itemBuilder: (_, i) => Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            label: Text(widget.lines[i].name, style: TextStyle(fontSize: 11.5, color: _lineIdx == i ? AppTheme.gold : Colors.white70)),
                            selected: _lineIdx == i,
                            showCheckmark: false,
                            onSelected: (_) async {
                              await _switchLine(i);
                              setSheet(() {});
                            },
                          ),
                        ),
                      ),
                    ),
                  Expanded(
                    child: GridView.builder(
                      padding: const EdgeInsets.all(16),
                      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                        crossAxisCount: 5,
                        mainAxisSpacing: 8,
                        crossAxisSpacing: 8,
                        childAspectRatio: 1.9,
                      ),
                      itemCount: line.episodes.length,
                      itemBuilder: (_, i) => InkWell(
                        onTap: () {
                          Navigator.of(ctx).pop();
                          _playEpisode(i);
                        },
                        child: Container(
                          alignment: Alignment.center,
                          decoration: BoxDecoration(
                            color: _epIdx == i ? AppTheme.gold.withValues(alpha: 0.2) : AppTheme.surfaceHigh,
                            borderRadius: BorderRadius.circular(8),
                            border: _epIdx == i ? Border.all(color: AppTheme.gold) : null,
                          ),
                          child: Text(
                            line.episodes[i].title,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(fontSize: 11, color: _epIdx == i ? AppTheme.gold : Colors.white),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        });
      },
    );
  }
}
