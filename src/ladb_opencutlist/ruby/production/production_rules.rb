module Ladb::OpenCutList

  # The rules of the Production Check, on plain values only : no SketchUp call,
  # so that they are testable outside SketchUp. All dimensions are inches.
  #
  # A part is a Hash :
  #   :name, :number, :material, :type (:none, :solid_wood, :sheet_good,
  #   :dimensional, :hardware), :length, :width, :thickness (cutting size),
  #   :std_available, :sizes ([ [ length, width ] ]), :lengths ([ length ]),
  #   :grained, :ignore_grain, :edge_count, :not_aligned, :open_solid, :paths
  module ProductionRules

    ERROR = 'Error'.freeze
    WARNING = 'Warning'.freeze

    TOLERANCE = 0.001

    DEFAULT_OPTIONS = {
      :min_banding_thickness => 0.5,  # Thinner sheet goods (backs, drawer bottoms) are not expected to be banded
      :min_part_size => 2.0           # Narrower parts are hard to hold on a saw or a CNC table
    }.freeze

    # Returns an Array of { :level, :rule, :name, :number, :material, :detail, :paths }, errors first
    def self.check(parts, options = {}, &format)
      options = DEFAULT_OPTIONS.merge(options)
      format ||= lambda { |v| "#{v.to_f.round(3)}\"" }
      issues = []
      parts.each do |part|
        next if part[:type] == :hardware
        _check_part(part, options, format) do |level, rule, detail|
          issues << _issue(part, level, rule, detail)
        end
      end
      _check_names(parts, issues, format)
      sort(issues)
    end

    # Instances of the same definition at the very same place are cut twice.
    # +placements+ : Array of { :name, :key, :path }
    def self.check_duplicates(placements)
      placements.group_by { |placement| placement[:key] }.values.select { |same| same.length > 1 }.map do |same|
        _issue(same.first.merge(:paths => same.map { |placement| placement[:path] }), ERROR, 'Duplicate part',
               "#{same.length} copies at exactly the same place: each one is counted in the cutlist")
      end
    end

    def self.sort(issues)
      issues.each_with_index.sort_by { |issue, index| [ issue[:level] == ERROR ? 0 : 1, issue[:rule], index ] }.map(&:first)
    end

    # Whether a length x width part fits at least one of the sheets.
    def self.fits_sheet?(length, width, sizes, can_rotate)
      sizes.any? do |sheet_length, sheet_width|
        _within?(length, sheet_length) && _within?(width, sheet_width) ||
          can_rotate && _within?(length, sheet_width) && _within?(width, sheet_length)
      end
    end

    # -----

    def self._within?(value, max)
      value.to_f <= max.to_f + TOLERANCE
    end

    def self._issue(part, level, rule, detail)
      { :level => level, :rule => rule, :name => part[:name], :number => part[:number], :material => part[:material], :detail => detail, :paths => part[:paths] || [] }
    end

    def self._check_part(part, options, format)

      if part[:type] == :none
        yield ERROR, 'No material', 'No material, or its type is not set in the Materials tab: the part cannot be nested or priced'
        return
      end

      unless part[:std_available]
        yield ERROR, 'Non-standard thickness', "#{format.call(part[:thickness])} is not in the thicknesses or sections of this material"
      end

      if part[:type] == :sheet_good
        sizes = part[:sizes] || []
        can_rotate = !part[:grained] || part[:ignore_grain]
        if sizes.empty?
          yield WARNING, 'No sheet size', 'This material has no standard sheet size: parts cannot be checked against it'
        elsif !fits_sheet?(part[:length], part[:width], sizes, can_rotate)
          turned = !can_rotate && fits_sheet?(part[:length], part[:width], sizes, true)
          yield ERROR, 'Larger than the sheet', "#{format.call(part[:length])} x #{format.call(part[:width])} fits no standard sheet#{turned ? ' with its grain direction (it would fit if turned)' : ''}"
        end
        if part[:edge_count].to_i == 0 && part[:thickness].to_f >= options[:min_banding_thickness].to_f - TOLERANCE
          yield WARNING, 'No edge banding', 'None of the four edges is banded'
        end
        if part[:grained] && part[:ignore_grain]
          yield WARNING, 'Grain ignored', 'Grained material, but the part is set to ignore grain direction'
        end
      elsif part[:type] == :dimensional
        lengths = part[:lengths] || []
        unless lengths.empty? || lengths.any? { |length| _within?(part[:length], length) }
          yield ERROR, 'Longer than the stock', "#{format.call(part[:length])} is longer than any standard length"
        end
      end

      if part[:width].to_f < options[:min_part_size].to_f - TOLERANCE && part[:type] != :dimensional
        yield WARNING, 'Small part', "#{format.call(part[:width])} wide: may be unsafe to cut or hold"
      end
      if part[:not_aligned]
        yield WARNING, 'Axes not aligned', 'The part axes do not follow its faces: its dimensions may be wrong'
      end
      if part[:open_solid]
        yield WARNING, 'Not a solid', 'The geometry is not a closed solid: check it before exporting to CNC'
      end

    end

    def self._check_names(parts, issues, format)
      named = parts.reject { |part| part[:type] == :hardware || part[:name].to_s.strip.empty? }
      named.group_by { |part| part[:name] }.each_value do |same|
        sizes = same.map { |part| [ part[:length], part[:width], part[:thickness] ].map { |v| v.to_f.round(2) } }.uniq
        next if sizes.length < 2
        issues << _issue(same.first.merge(:number => same.map { |part| part[:number] }.join(', '), :paths => same.map { |part| part[:paths] || [] }.flatten(1)),
                         WARNING, 'Same name, different sizes', "#{sizes.length} sizes share this name: labels can be mixed up")
      end
    end

    private_class_method :_within?, :_issue, :_check_part, :_check_names

  end

end
