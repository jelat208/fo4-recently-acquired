package {
    import flash.geom.Point;
    import flash.geom.Rectangle;

    // All bounds use player-panel coordinates. Return null if a layout has
    // no safe space so the caller can try another location or omit the strip.
    public final class ContainerControlPlacement {
        public static const WIDTH:Number = 126;
        public static const HEIGHT:Number = 24;
        public static const COMPACT_BUTTON_WIDTH:Number = 32;
        public static const COMPACT_BUTTON_GAP:Number = 4;
        public static const COMPACT_WIDTH:Number = 2 * COMPACT_BUTTON_WIDTH + COMPACT_BUTTON_GAP;
        private static const GAP:Number = 8;

        // Text headers can leave room beside the arrows or below the title.
        public static function place(title:Rectangle, bracket:Rectangle, rowTop:Number):Point {
            if (!valid(title) || !valid(bracket) || !isFinite(rowTop)) return null;
            var x:Number = Math.max(title.right, bracket.left) + GAP;
            var y:Number = Math.min(title.top + (title.height - HEIGHT) / 2, rowTop - GAP - HEIGHT);
            if (x + WIDTH <= bracket.right - GAP && y >= title.top) return new Point(x, y);

            x = bracket.left + GAP;
            y = title.bottom + GAP;
            if (x + WIDTH <= bracket.right - GAP && y + HEIGHT <= rowTop - GAP) return new Point(x, y);
            return null;
        }

        // Icon sets vary with the installed categories. Fit the full buttons
        // first and shrink them only when the last icon leaves too little room.
        public static function besideIcons(tabs:Rectangle, bracket:Rectangle, rowTop:Number):Rectangle {
            if (!valid(tabs) || !valid(bracket) || !isFinite(rowTop)) return null;
            var gap:Number = 4;
            var x:Number = Math.max(tabs.right, bracket.left) + gap;
            // Keep the strip above the bracket and rows, even if centering it
            // on the icons would place it too low.
            var centeredY:Number = tabs.top + Math.max(0, (tabs.height - HEIGHT) / 2);
            var y:Number = Math.min(centeredY, Math.min(bracket.top, rowTop) - 1 - HEIGHT);
            if (y < tabs.top) return null;
            var available:Number = bracket.right - gap - x;
            if (available >= WIDTH) return new Rectangle(x, y, WIDTH, HEIGHT);
            if (available >= COMPACT_WIDTH) return new Rectangle(x, y, COMPACT_WIDTH, HEIGHT);
            return null;
        }

        // Prefer the right side of the footer, clear of the native list and
        // the measured bounds of weight, caps, and other panel children.
        public static function footer(bracket:Rectangle, rowBottom:Number, occupied:Array):Rectangle {
            if (!valid(bracket) || !isFinite(rowBottom)) return null;
            var y:Number = bracket.bottom - 4 - HEIGHT;
            if (y < rowBottom + 2 || y < bracket.top) return null;

            for each (var width:Number in [WIDTH, COMPACT_WIDTH]) {
                var candidate:Rectangle = new Rectangle(bracket.right - GAP - width, y, width, HEIGHT);
                while (candidate.left >= bracket.left + GAP) {
                    var edge:Number = candidate.right;
                    for each (var obstacle:Rectangle in occupied) {
                        if (!valid(obstacle)) continue;
                        var safe:Rectangle = obstacle.clone();
                        safe.inflate(4, 2);
                        if (candidate.intersects(safe)) edge = Math.min(edge, safe.left);
                    }
                    if (edge == candidate.right) return candidate;
                    candidate.x = edge - width;
                }
            }
            return null;
        }

        private static function valid(bounds:Rectangle):Boolean {
            return bounds && isFinite(bounds.left) && isFinite(bounds.top) &&
                isFinite(bounds.right) && isFinite(bounds.bottom) && bounds.width > 0 && bounds.height > 0;
        }
    }
}
