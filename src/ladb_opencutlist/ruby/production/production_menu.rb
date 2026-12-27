module Ladb::OpenCutList

  # Menu entries of the production features. They are kept apart from the
  # upstream code, texts included, to keep merging it easy.
  module ProductionMenu

    PREFERENCES_KEY = 'ladb_opencutlist_production_handles'.freeze

    PULLS = { 'Built-in D-pull 128 mm (5.04 in)' => 128, 'Built-in D-pull 160 mm (6.30 in)' => 160, 'Built-in D-pull 192 mm (7.56 in)' => 192 }.freeze
    LOAD_FILE = 'Load a SketchUp file...'.freeze

    ORIENTATIONS = { 'Vertical' => :vertical, 'Horizontal' => :horizontal }.freeze
    SIDES = { 'Automatic (opposite the hinges)' => :auto, 'Left' => :left, 'Center' => :center, 'Right' => :right }.freeze
    LEVELS = { 'Top' => :top, 'Middle' => :middle, 'Bottom' => :bottom }.freeze
    FACINGS = { 'Automatic' => false, 'Reversed' => true }.freeze

    # The given block tells whether the plugin can run
    def self.setup(menu)
      menu.add_separator
      menu.add_item('Production Check...') {
        if yield
          require_relative 'production_check'
          ProductionCheck.show
        end
      }
      menu.add_item('Place Handles...') { place_handles if yield }
      menu.add_item('Remove Handles') { remove_handles if yield }
    end

    def self.place_handles
      placer, fronts = _placer_and_fronts
      return if placer.nil?
      model = Sketchup.active_model

      components = model.definitions.reject { |definition| definition.group? || definition.image? || definition.name.include?('|') }.map(&:name).sort
      choices = PULLS.keys + [ LOAD_FILE ] + components
      lists = [ choices, ORIENTATIONS.keys, SIDES.keys, LEVELS.keys, nil, nil, FACINGS.keys ]
      defaults = [ choices.first, 'Vertical', SIDES.keys.first, 'Top', 1.5.to_l.to_s, 2.to_l.to_s, 'Automatic' ].each_with_index.map { |default, index|
        next default if index == 4 || index == 5
        value = Sketchup.read_default(PREFERENCES_KEY, index.to_s, default)
        lists[index].include?(value) ? value : default
      }
      [ 4, 5 ].each { |index|
        value = Sketchup.read_default(PREFERENCES_KEY, index.to_s, nil)
        defaults[index] = value.to_f.to_l.to_s unless value.nil?
      }
      values = UI.inputbox(
        [ 'Handle', 'Direction', 'Side', 'Height', 'Gap to side edge', 'Gap to top/bottom edge', 'Outer face' ],
        defaults, lists.map { |list| list.nil? ? '' : list.join('|') }, "Place handles on #{fronts.length} front(s)"
      )
      return unless values

      begin
        gap_x, gap_y = values[4].to_s.to_l.to_f, values[5].to_s.to_l.to_f
      rescue ArgumentError
        UI.messagebox('Please enter valid lengths for the gaps.')
        return
      end
      if gap_x < 0 || gap_y < 0
        UI.messagebox('Gaps cannot be negative.')
        return
      end

      file = nil
      if values[0] == LOAD_FILE
        file = UI.openpanel('Handle component', '', 'SketchUp|*.skp||')
        return if file.nil?
      end

      values.each_with_index { |value, index|
        next if value.to_s =~ /["\\]/ && index != 4 && index != 5   # Not safely read back by SketchUp
        Sketchup.write_default(PREFERENCES_KEY, index.to_s, index == 4 ? gap_x : index == 5 ? gap_y : value)
      }

      result = _operation(model, 'Place Handles') {
        definition = if file
                       model.definitions.load(file)
                     elsif PULLS.key?(values[0])
                       HandlePlacer.fetch_or_create_pull(model, PULLS[values[0]] / 25.4)
                     else
                       model.definitions[values[0]]
                     end
        raise 'The handle component could not be loaded.' if definition.nil?
        raise 'The handle component is used by one of the fronts or their cabinet: choose another one.' if fronts.any? { |front|
          (front.path + [ front.instance ]).any? { |entity| entity.definition == definition }
        }
        placer.place(fronts, definition, {
          :orientation => ORIENTATIONS[values[1]], :side => SIDES[values[2]], :level => LEVELS[values[3]],
          :gap_x => gap_x, :gap_y => gap_y, :reverse => FACINGS[values[6]]
        })
      }
      return if result.nil?
      message = "#{result[:placed]} handle(s) placed."
      message += "\n#{result[:skipped]} front(s) skipped: not upright, or too small for this handle and these gaps." if result[:skipped] > 0
      UI.messagebox(message)
    end

    def self.remove_handles
      placer, fronts = _placer_and_fronts
      return if placer.nil?
      count = _operation(Sketchup.active_model, 'Remove Handles') { placer.remove(fronts) }
      UI.messagebox("#{count} handle(s) removed.") unless count.nil?
    end

    # -----

    def self._placer_and_fronts
      model = Sketchup.active_model
      return nil if model.nil?
      require_relative 'handle_placer'
      unless model.active_path.nil?
        UI.messagebox('Please close the open group or component first.')
        return nil
      end
      placer = HandlePlacer.new(model)
      fronts = placer.fronts
      if fronts.empty?
        UI.messagebox("No front found.\n\nSelect the doors and drawer fronts, or cabinets whose fronts were drawn with the Smart Build Front Panel tool.")
        return nil
      end
      [ placer, fronts ]
    end

    # All in one undo step, nothing being changed if it fails
    def self._operation(model, name)
      model.start_operation(name, true)
      result = yield
      model.commit_operation
      result
    rescue StandardError => e
      model.abort_operation
      UI.messagebox("#{name} failed: #{e.message}")
      nil
    end

    private_class_method :_placer_and_fronts, :_operation

  end

end
