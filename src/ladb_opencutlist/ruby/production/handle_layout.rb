module Ladb::OpenCutList

  # Where a handle goes on a front, on plain values only (inches). The front is
  # seen from outside : x from its left edge, y from its bottom edge.
  module HandleLayout

    # Side of the handle : away from the hinges. +hinge_xs+ : their x positions.
    def self.resolve_side(side, width, hinge_xs)
      return side unless side == :auto
      return :right if hinge_xs.empty?
      offset = hinge_xs.inject(0.0) { |sum, x| sum + x } / hinge_xs.length - width / 2.0
      return :center if offset.abs < width * 0.1   # Hinged at top or bottom
      offset > 0 ? :left : :right
    end

    # Center [ x, y ] of the handle, nil if it does not fit the front.
    # +size_x+, +size_y+ : overall size of the handle once oriented
    # +gap_x+, +gap_y+ : clear distance from the edges of the front to the
    # handle, ignored in the directions it is centered in
    def self.center(width, height, size_x, size_y, side, level, gap_x, gap_y)
      x = _place(width, size_x, { :left => -1, :center => 0, :right => 1 }.fetch(side), gap_x)
      y = _place(height, size_y, { :bottom => -1, :middle => 0, :top => 1 }.fetch(level), gap_y)
      x.nil? || y.nil? ? nil : [ x, y ]
    end

    def self._place(length, size, direction, gap)
      gap = 0.0 if direction == 0
      return nil if gap < 0 || size + gap > length + 0.001
      return length / 2.0 if direction == 0
      direction < 0 ? gap + size / 2.0 : length - gap - size / 2.0
    end
    private_class_method :_place

  end

end
