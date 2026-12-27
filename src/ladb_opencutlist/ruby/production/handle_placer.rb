module Ladb::OpenCutList

  require_relative 'handle_layout'
  require_relative '../model/attributes/definition_attributes'
  require_relative '../model/attributes/material_attributes'

  # Puts a handle on many door and drawer fronts at once, and replaces or
  # removes them later. Fronts are those drawn by the Smart Build Front Panel
  # Tool (role 'front_panel') found in the selection, or in the whole model if
  # nothing is selected ; any other flat panel has to be selected itself.
  #
  # A handle is laid beside its front, never in it, so the front keeps its
  # cutting size. In a component used several times, every copy gets it.
  #
  # Handle components are drawn with X along the handle and Z away from the
  # front.
  class HandlePlacer

    ATTRIBUTE_DICTIONARY = 'ladb_opencutlist_production'.freeze
    ATTRIBUTE_KEY = 'handle'.freeze
    MATERIAL_NAME = 'Handles'.freeze

    Front = Struct.new(:instance, :entities, :path, :transformation)   # path : containers ; transformation : theirs

    def initialize(model)
      @model = model
    end

    # -- Fronts --

    def self.handle?(entity)
      container?(entity) && entity.get_attribute(ATTRIBUTE_DICTIONARY, ATTRIBUTE_KEY, false) ? true : false
    end

    def self.container?(entity)
      entity.is_a?(Sketchup::Group) || entity.is_a?(Sketchup::ComponentInstance)
    end

    # The model must have no container open for edition
    def fronts
      found = {}
      if @model.selection.empty?
        _find_fronts(@model.entities, [], Geom::Transformation.new, found)
      else
        @model.selection.each do |entity|
          next if !HandlePlacer.container?(entity) || HandlePlacer.handle?(entity)
          before = found.length
          _find_fronts([ entity ], [], Geom::Transformation.new, found, @model.entities)
          if found.length == before && _panel?(entity)
            found[entity] = Front.new(entity, @model.entities, [], Geom::Transformation.new)
          end
        end
      end
      found.values
    end

    # -- Actions --

    # Returns { :placed, :skipped } counts, :skipped being those with no room
    # for the handle or not standing upright
    def place(fronts, handle_definition, options)
      result = { :placed => 0, :skipped => 0 }
      material = MaterialAttributes.fetch_or_create_material(@model, MATERIAL_NAME, MaterialAttributes::TYPE_HARDWARE)
      fronts.each do |front|
        transformation = placement(front, handle_definition, options)
        if transformation.nil?
          result[:skipped] += 1
          next
        end
        remove([ front ])
        handle = front.entities.add_instance(handle_definition, transformation)
        handle.set_attribute(ATTRIBUTE_DICTIONARY, ATTRIBUTE_KEY, true)
        handle.material = material   # Counted as hardware by the cutlist
        result[:placed] += 1
      end
      result
    end

    # Removes the handles lying on the given fronts, returns their count
    def remove(fronts)
      count = 0
      fronts.each do |front|
        handles = front.entities.select { |entity| HandlePlacer.handle?(entity) && _on_front?(entity, front.instance) }
        count += handles.length
        front.entities.erase_entities(handles) unless handles.empty?
      end
      count
    end

    # The transformation of the handle among the entities holding the front,
    # nil if it cannot be placed.
    def placement(front, handle_definition, options)
      frame = _frame(front, options[:reverse])
      return nil if frame.nil?

      bounds = handle_definition.bounds
      size_l, size_w = (bounds.max.x - bounds.min.x).to_f, (bounds.max.y - bounds.min.y).to_f
      vertical = options[:orientation] == :vertical
      size_x, size_y = vertical ? [ size_w, size_l ] : [ size_l, size_w ]

      hinge_xs = _hinge_centers(front.instance.definition).map { |point|
        (point.transform(front.transformation * front.instance.transformation) - frame[:origin]).dot(frame[:right])
      }
      side = HandleLayout.resolve_side(options[:side], frame[:width], hinge_xs)
      center = HandleLayout.center(frame[:width], frame[:height], size_x, size_y, side, options[:level], options[:gap_x], options[:gap_y])
      return nil if center.nil?

      x_axis = vertical ? frame[:up] : frame[:right]
      z_axis = frame[:out]
      y_axis = z_axis.cross(x_axis)
      point = _offset(_offset(frame[:origin], frame[:right], center[0]), frame[:up], center[1])
      # From the point of the handle that lies on the front to its own origin
      point = _offset(point, x_axis, -(bounds.min.x + bounds.max.x).to_f / 2.0)
      point = _offset(point, y_axis, -(bounds.min.y + bounds.max.y).to_f / 2.0)
      point = _offset(point, z_axis, -bounds.min.z.to_f)
      front.transformation.inverse * Geom::Transformation.axes(point, x_axis, y_axis, z_axis)
    end

    # -- Built-in handle --

    # A plain D-pull. +centers+ : drilling distance
    def self.fetch_or_create_pull(model, centers)
      name = "Handle D-pull #{(centers.to_f * 25.4).round}"
      definition = model.definitions[name]
      return definition unless definition.nil?
      bar = 10.0 / 25.4
      projection = 32.0 / 25.4
      length = centers.to_f + bar
      definition = model.definitions.add(name)
      profile = [ [ 0, 0 ], [ bar, 0 ], [ bar, projection - bar ], [ length - bar, projection - bar ], [ length - bar, 0 ], [ length, 0 ], [ length, projection ], [ 0, projection ] ]
      face = definition.entities.add_face(profile.map { |x, z| Geom::Point3d.new(x, 0, z) })
      face.pushpull(face.normal.y > 0 ? bar : -bar)
      definition
    end

    # -----

    private

    def _offset(point, axis, distance)
      Geom::Point3d.new(point.x.to_f + axis.x * distance, point.y.to_f + axis.y * distance, point.z.to_f + axis.z * distance)
    end

    # Fronts are keyed by instance : one held by a component used several times
    # is the same entity in each of its copies
    def _find_fronts(entities, path, transformation, found, holder = entities)
      entities.each do |entity|
        next if !HandlePlacer.container?(entity) || HandlePlacer.handle?(entity) || !entity.visible?
        if DefinitionAttributes.role_of(entity) == DefinitionAttributes::ROLE_FRONT_PANEL
          found[entity] = Front.new(entity, holder, path, transformation) unless found.key?(entity)
        else
          _find_fronts(entity.definition.entities, path + [ entity ], transformation * entity.transformation, found)
        end
      end
    end

    def _hinge?(entity)
      return false unless HandlePlacer.container?(entity)
      DefinitionAttributes.role_of(entity) == DefinitionAttributes::ROLE_HINGE || entity.definition.entities.any? { |e| _hinge?(e) }
    end

    def _hinge_centers(definition)
      definition.entities.select { |entity| _hinge?(entity) }.map { |entity|
        min, max = entity.bounds.min, entity.bounds.max
        Geom::Point3d.new((min.x.to_f + max.x.to_f) / 2.0, (min.y.to_f + max.y.to_f) / 2.0, (min.z.to_f + max.z.to_f) / 2.0)
      }
    end

    # [ min, max ] of the front itself, without its hinges, nil if empty
    def _panel_bounds(definition)
      bounds = definition.entities.select { |entity|
        entity.is_a?(Sketchup::Face) || HandlePlacer.container?(entity) && !_hinge?(entity)
      }.map(&:bounds)
      return nil if bounds.empty?
      [ :x, :y, :z ].map { |c| [ bounds.map { |b| b.min.send(c).to_f }.min, bounds.map { |b| b.max.send(c).to_f }.max ] }.transpose
    end

    def _panel?(instance)
      min, max = _panel_bounds(instance.definition)
      return false if min.nil?
      scales = _scales(instance.transformation)
      sizes = [ 0, 1, 2 ].map { |i| (max[i] - min[i]) * scales[i] }.sort
      sizes[0] > 0 && sizes[0] <= 2.5 && sizes[0] * 2 <= sizes[1]
    end

    def _scales(transformation)
      m = transformation.to_a
      w = m[15].to_f
      [ 0, 4, 8 ].map { |i| Math.sqrt(m[i]**2 + m[i + 1]**2 + m[i + 2]**2) / w }
    end

    # The front in world space, seen from outside : :origin is the bottom left
    # corner of its outer face. nil if it does not stand upright.
    def _frame(front, reverse)
      min, max = _panel_bounds(front.instance.definition)
      return nil if min.nil?
      transformation = front.transformation * front.instance.transformation
      scales = _scales(transformation)
      sizes = [ 0, 1, 2 ].map { |i| (max[i] - min[i]) * scales[i] }
      axes = [ transformation.xaxis, transformation.yaxis, transformation.zaxis ].map(&:normalize)

      out_index = sizes.index(sizes.min)
      up_index = ([ 0, 1, 2 ] - [ out_index ]).max_by { |i| axes[i].z.abs }
      right_index = ([ 0, 1, 2 ] - [ out_index, up_index ]).first
      return nil if axes[up_index].z.abs < 0.7

      center = Geom::Point3d.new(*[ 0, 1, 2 ].map { |i| (min[i] + max[i]) / 2.0 }).transform(transformation)
      up = axes[up_index].z < 0 ? axes[up_index].reverse : axes[up_index]
      out = axes[out_index]
      out = out.reverse if _outward(front, center, out) < 0
      out = out.reverse if reverse
      right = up.cross(out)

      origin = _offset(_offset(_offset(center, out, sizes[out_index] / 2.0), up, -sizes[up_index] / 2.0), right, -sizes[right_index] / 2.0)
      { :origin => origin, :right => right, :up => up, :out => out, :width => sizes[right_index], :height => sizes[up_index] }
    end

    # Positive if +axis+ points away from the cabinet : from the closest
    # container the front is not in the middle of, else towards the camera
    def _outward(front, center, axis)
      transformations = [ Geom::Transformation.new ]
      front.path.each { |container| transformations << transformations.last * container.transformation }
      front.path.each_with_index.to_a.reverse.each do |container, index|
        min, max = container.definition.bounds.min, container.definition.bounds.max
        middle = Geom::Point3d.new((min.x.to_f + max.x.to_f) / 2.0, (min.y.to_f + max.y.to_f) / 2.0, (min.z.to_f + max.z.to_f) / 2.0).transform(transformations[index + 1])
        distance = (center - middle).dot(axis)
        return distance if distance.abs > 1.0
      end
      (@model.active_view.camera.eye - center).dot(axis)
    end

    # Whether the center of the handle is in the bounds of the front, 3" around.
    # A handle never overlaps the next front in its own plane : it is centered
    # in its front, so only the direction it stands out in needs the margin.
    def _on_front?(handle, instance)
      h, f = handle.bounds, instance.bounds
      sizes = [ :x, :y, :z ].map { |c| (f.max.send(c) - f.min.send(c)).to_f }
      thin = sizes.index(sizes.min)
      [ :x, :y, :z ].each_with_index.all? do |c, index|
        middle = (h.min.send(c).to_f + h.max.send(c).to_f) / 2.0
        margin = index == thin ? 3.0 : 0.0
        middle >= f.min.send(c).to_f - margin && middle <= f.max.send(c).to_f + margin
      end
    end

  end

end
