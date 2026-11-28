import 'package:cached_network_image/cached_network_image.dart';
import 'package:flutter/material.dart';

import '../core/models.dart';
import '../core/sources.dart';
import '../theme.dart';

class PosterCard extends StatelessWidget {
  final VideoItem item;
  final VoidCallback onTap;
  final double? width;

  const PosterCard({super.key, required this.item, required this.onTap, this.width});

  @override
  Widget build(BuildContext context) {
    final url = SourceRepo.I.imageUrl(item);
    final remarks = item.remarks.trim();

    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: onTap,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          AspectRatio(
            aspectRatio: 2 / 3,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Stack(
                fit: StackFit.expand,
                children: [
                  url.isEmpty
                      ? const _Placeholder()
                      : CachedNetworkImage(
                          imageUrl: url,
                          fit: BoxFit.cover,
                          fadeInDuration: const Duration(milliseconds: 200),
                          placeholder: (_, __) => const _Placeholder(),
                          errorWidget: (_, __, ___) => const _Placeholder(broken: true),
                        ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: Container(
                      height: 46,
                      decoration: const BoxDecoration(
                        gradient: LinearGradient(
                          begin: Alignment.topCenter,
                          end: Alignment.bottomCenter,
                          colors: [Colors.transparent, Color(0xCC000000)],
                        ),
                      ),
                    ),
                  ),
                  if (remarks.isNotEmpty)
                    Positioned(
                      left: 6,
                      right: 6,
                      bottom: 5,
                      child: Text(
                        remarks,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontSize: 10.5, color: Colors.white, fontWeight: FontWeight.w600),
                      ),
                    ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 6),
          Text(
            item.name,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.25, color: Color(0xFFEDEFF5)),
          ),
        ],
      ),
    );
  }
}

class _Placeholder extends StatelessWidget {
  final bool broken;
  const _Placeholder({this.broken = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF23262F), Color(0xFF14161C)],
        ),
      ),
      alignment: Alignment.center,
      child: Icon(
        broken ? Icons.broken_image_outlined : Icons.movie_outlined,
        color: AppTheme.textDim.withValues(alpha: 0.5),
        size: 30,
      ),
    );
  }
}
