# Production Check and Place Handles. Headless only : the placer runs on the
# fake entities below.
#
#   ruby test/headless/run.rb test/TC_Ladb_Production.rb

require 'testup/testcase'

class Length
  Decimal, Architectural, Engineering, Fractional = 0, 1, 2, 3 unless const_defined?(:Decimal)
  Inches, Feet, Millimeter, Centimeter, Meter, Yard = 0, 1, 2, 3, 4, 5 unless const_defined?(:Inches)
end

module Sketchup
  def self.version_number; 1700000000; end unless respond_to?(:version_number)
  module RegionalSettings; def self.decimal_separator; '.'; end; end unless const_defined?(:RegionalSettings)
  class Face; end unless const_defined?(:Face)
  class Group; end unless const_defined?(:Group)
  class ComponentInstance; end unless const_defined?(:ComponentInstance)
  class ComponentDefinition; end unless const_defined?(:ComponentDefinition)
end

module Ladb
  module OpenCutList
    class Plugin
      ATTRIBUTE_DICTIONARY = 'ladb_opencutlist'.freeze unless const_defined?(:ATTRIBUTE_DICTIONARY)
      SU_ATTRIBUTE_DICTIONARY = 'SU_DefinitionSet'.freeze unless const_defined?(:SU_ATTRIBUTE_DICTIONARY)
    end
  end
end

require_relative '../src/ladb_opencutlist/ruby/production/production_check'
require_relative '../src/ladb_opencutlist/ruby/production/handle_placer'

class TC_Ladb_Production < TestUp::TestCase

  Rules = Ladb::OpenCutList::ProductionRules
  Layout = Ladb::OpenCutList::HandleLayout
  Placer = Ladb::OpenCutList::HandlePlacer
  ID = Geom::Transformation.new

  Box = Struct.new(:min, :max)
  def self.box(points)
    Box.new(*[ :min, :max ].map { |m| Geom::Point3d.new(*[ :x, :y, :z ].map { |c| points.map { |p| p.send(c).to_f }.send(m) }) })
  end
  def self.corners(b)
    [ b.min.x, b.max.x ].product([ b.min.y, b.max.y ], [ b.min.z, b.max.z ]).map { |p| Geom::Point3d.new(*p.map(&:to_f)) }
  end

  module Attributes
    def set_attribute(_, key, value); (@attributes ||= {})[key] = value; end
    def get_attribute(_, key, default = nil); (@attributes ||= {}).fetch(key, default); end
  end
  class FakeFace < Sketchup::Face
    attr_reader :bounds
    def initialize(*size); @bounds = TC_Ladb_Production.box([ Geom::Point3d.new(0, 0, 0), Geom::Point3d.new(*size) ]); end
  end
  class FakeEntities < Array
    def add_instance(definition, transformation); push(FakeInstance.new(definition, transformation)); last; end
    def erase_entities(entities); reject! { |e| entities.include?(e) }; end
  end
  class FakeDefinition < Sketchup::ComponentDefinition
    include Attributes
    attr_reader :entities
    def initialize(role, *entities); @entities = FakeEntities.new(entities); set_attribute(nil, 'role', role); end
    def bounds; TC_Ladb_Production.box(@entities.flat_map { |e| TC_Ladb_Production.corners(e.bounds) }); end
  end
  class FakeInstance < Sketchup::ComponentInstance
    include Attributes
    attr_reader :definition, :transformation
    attr_accessor :material
    def initialize(definition, transformation = ID); @definition, @transformation = definition, transformation; end
    def bounds; TC_Ladb_Production.box(TC_Ladb_Production.corners(@definition.bounds).map { |p| p.transform(@transformation) }); end
    def visible?; true; end
  end
  Camera = Struct.new(:eye)
  View = Struct.new(:camera)
  FakeModel = Struct.new(:entities, :selection, :active_view, :materials)

  # ----- Rules

  def _part(values = {})
    { :name => 'Side', :number => 'A', :material => 'Ply', :type => :sheet_good, :length => 30, :width => 20, :thickness => 0.709,
      :std_available => true, :sizes => [ [ 96, 48 ] ], :grained => true, :ignore_grain => false, :edge_count => 1 }.merge(values)
  end

  def _rules(*parts)
    Rules.check(parts).map { |issue| issue[:rule] }
  end

  def test_rules
    assert_equal([], _rules(_part))
    assert_equal([ 'No material' ], _rules(_part(:type => :none)))
    assert_equal([ 'Non-standard thickness' ], _rules(_part(:std_available => false)))
    assert_equal([ 'No sheet size' ], _rules(_part(:sizes => [])))
    assert_equal([ 'No edge banding' ], _rules(_part(:edge_count => 0)))
    assert_equal([], _rules(_part(:edge_count => 0, :thickness => 0.25)), 'thin backs are not banded')
    assert_equal([ 'Small part' ], _rules(_part(:width => 1.5)))
    assert_equal([ 'Axes not aligned', 'Not a solid' ], _rules(_part(:not_aligned => true, :open_solid => true)))
    assert_equal([ 'Longer than the stock' ], _rules(_part(:type => :dimensional, :lengths => [ 96 ], :length => 100)))
    assert_equal([], _rules(_part(:type => :hardware, :width => 0.1, :std_available => false)))
  end

  def test_sheet_and_grain
    assert_equal([], _rules(_part(:length => 96, :width => 48)), 'exactly a full sheet')
    assert_equal([ 'Larger than the sheet' ], _rules(_part(:length => 97)))
    assert_equal([ 'Larger than the sheet' ], _rules(_part(:length => 20, :width => 60)), 'grain forbids turning')
    assert_equal([], _rules(_part(:length => 20, :width => 60, :grained => false)))
    assert_equal([ 'Grain ignored' ], _rules(_part(:length => 20, :width => 60, :ignore_grain => true)))
  end

  def test_names_duplicates_and_order
    assert_equal([ 'Same name, different sizes' ], _rules(_part, _part(:length => 40)))
    duplicates = Rules.check_duplicates([ { :name => 'A', :key => 1, :path => [ 1 ] }, { :name => 'A', :key => 1, :path => [ 2 ] }, { :name => 'A', :key => 2, :path => [ 3 ] } ])
    assert_equal([ [ [ 1 ], [ 2 ] ] ], duplicates.map { |issue| issue[:paths] })
    assert_equal([ 'Error', 'Warning' ], Rules.check([ _part(:edge_count => 0, :length => 97) ]).map { |issue| issue[:level] })
  end

  # ----- Layout

  def test_layout
    assert_equal([ 14.0, 25.0 ], Layout.center(16.0, 30.0, 1.0, 6.0, :right, :top, 1.5, 2.0))
    assert_equal([ 8.0, 4.0 ], Layout.center(16.0, 8.0, 6.0, 1.0, :center, :middle, 1.5, 2.0))
    assert_nil(Layout.center(16.0, 7.0, 1.0, 6.0, :right, :top, 1.5, 2.0))
    assert_equal(:right, Layout.resolve_side(:auto, 16.0, [ 1.0, 1.0 ]))
    assert_equal(:left, Layout.resolve_side(:auto, 16.0, [ 15.0 ]))
    assert_equal(:center, Layout.resolve_side(:auto, 16.0, [ 2.0, 14.0 ]))
  end

  # ----- Placer

  # A 16 x 30 door, drawn X = width, Y = height, Z = thickness, hinged at +hinge_x+
  def _door(hinge_x = nil, role = 'front_panel')
    entities = [ FakeFace.new(16, 30, 0.75) ]
    entities << FakeInstance.new(FakeDefinition.new('hinge', FakeFace.new(1, 1, 3)), Geom::Transformation.translation(Geom::Vector3d.new(hinge_x, 4, -3))) unless hinge_x.nil?
    FakeDefinition.new(role, *entities)
  end

  # Standing in the cabinet front plane, facing -Y
  def _standing(definition, x = 0, y = 0)
    FakeInstance.new(definition, Geom::Transformation.axes(Geom::Point3d.new(x, y, 0), Geom::Vector3d.new(1, 0, 0), Geom::Vector3d.new(0, 0, 1), Geom::Vector3d.new(0, -1, 0)))
  end

  def _handle
    @handle ||= FakeDefinition.new(nil, FakeFace.new(6, 0.5, 1.25))
  end

  def _model(entities, selection = [])
    materials = {}
    materials['Handles'] = :hardware
    FakeModel.new(FakeEntities.new(entities), selection, View.new(Camera.new(Geom::Point3d.new(8, -200, 40))), materials)
  end

  OPTIONS = { :orientation => :vertical, :side => :auto, :level => :top, :gap_x => 1.5, :gap_y => 2.0 }

  # World bounds of the only handle among the given entities
  def _placed(entities, transformation = ID)
    handles = entities.select { |e| Placer.handle?(e) }
    assert_equal(1, handles.length)
    b = self.class.box(self.class.corners(handles.first.definition.bounds).map { |p| p.transform(transformation * handles.first.transformation) })
    [ b.min, b.max ].map { |p| [ p.x, p.y, p.z ].map { |v| v.to_f.round(4) + 0.0 } }
  end

  def _place(model, options = {})
    placer = Placer.new(model)
    placer.place(placer.fronts, _handle, OPTIONS.merge(options))
  end

  def test_door_in_the_model_faces_the_camera
    model = _model([ _standing(_door(1)) ])
    assert_equal({ :placed => 1, :skipped => 0 }, _place(model))
    # Hinged left : 1.5 from the right edge, 2 from the top, laid on y = -0.75
    assert_equal([ [ 14.0, -2.0, 22.0 ], [ 14.5, -0.75, 28.0 ] ], _placed(model.entities))
    assert_equal(:hardware, model.entities.last.material)
  end

  def test_side_follows_the_hinges
    model = _model([ _standing(_door(14)) ])
    _place(model)
    assert_equal([ [ 1.5, -2.0, 22.0 ], [ 2.0, -0.75, 28.0 ] ], _placed(model.entities))
  end

  def test_horizontal_centered_drawer
    model = _model([ _standing(_door) ])
    _place(model, :orientation => :horizontal, :side => :center, :level => :middle)
    assert_equal([ [ 5.0, -2.0, 14.75 ], [ 11.0, -0.75, 15.25 ] ], _placed(model.entities))
  end

  # The cabinet tells the outer face, though the camera is on the other side
  def test_door_of_a_turned_cabinet
    cabinet = FakeDefinition.new(nil, FakeInstance.new(FakeDefinition.new(nil, FakeFace.new(16, 24, 30))), _standing(_door(1)))
    turned = Geom::Transformation.axes(Geom::Point3d.new(100, 50, 5), Geom::Vector3d.new(-1, 0, 0), Geom::Vector3d.new(0, -1, 0), Geom::Vector3d.new(0, 0, 1))
    model = _model([ FakeInstance.new(cabinet, turned) ])
    assert_equal(1, _place(model)[:placed])
    assert_equal([ [ 85.5, 50.75, 27.0 ], [ 86.0, 52.0, 33.0 ] ], _placed(cabinet.entities, turned))
  end

  def test_mirrored_door
    mirror = Geom::Transformation.new([ -1, 0, 0, 0, 0, 1, 0, 0, 0, 0, 1, 0, 40, 0, 0, 1 ])
    cabinet = FakeDefinition.new(nil, FakeInstance.new(FakeDefinition.new(nil, FakeFace.new(16, 24, 30))), _standing(_door(1)))
    model = _model([ FakeInstance.new(cabinet, mirror) ])
    _place(model)
    # The door spans x 24..40, hinged right : handle on its left
    assert_equal([ [ 25.5, -2.0, 22.0 ], [ 26.0, -0.75, 28.0 ] ], _placed(cabinet.entities, mirror))
  end

  def test_component_used_twice_gets_one_handle
    cabinet = FakeDefinition.new(nil, FakeInstance.new(FakeDefinition.new(nil, FakeFace.new(16, 24, 30))), _standing(_door(1)))
    model = _model([ FakeInstance.new(cabinet), FakeInstance.new(cabinet, Geom::Transformation.translation(Geom::Vector3d.new(20, 0, 0))) ])
    assert_equal(1, _place(model)[:placed])
  end

  def test_replace_and_remove
    model = _model([ _standing(_door(1)), _standing(_door(14), 16.125) ])
    _place(model)
    _place(model, :level => :bottom)
    assert_equal(4, model.entities.length, 'handles are replaced, not added')
    placer = Placer.new(model)
    assert_equal(1, placer.remove(placer.fronts.first(1)), 'the handle of the next door stays')
    assert_equal(1, placer.remove(placer.fronts))
    assert_equal(2, model.entities.length)
  end

  def test_skipped_and_selection
    lying = FakeInstance.new(_door)
    assert_equal({ :placed => 0, :skipped => 1 }, _place(_model([ lying ])))
    model = _model([ _standing(_door(nil, nil)) ])
    assert_equal(0, Placer.new(model).fronts.length, 'a panel without role is not a front...')
    model.selection = [ model.entities.first ]
    assert_equal({ :placed => 1, :skipped => 0 }, _place(model), '...unless selected itself')
  end

  def test_too_small_front_keeps_its_handle
    model = _model([ _standing(_door(1)) ])
    _place(model)
    assert_equal({ :placed => 0, :skipped => 1 }, _place(model, :gap_y => 25.0))
    assert_equal(2, model.entities.length)
  end

  # ----- Check

  CheckModel = Struct.new(:active_path, :selection)
  Attrs = Struct.new(:type, :grained, :l_std_sizes, :l_std_lengths)
  Size = Struct.new(:length, :width, :thickness)
  Info = Struct.new(:path, :transformation) { def entity; path.last; end }
  PartDef = Struct.new(:name, :number, :virtual, :instance_infos, :cutting_length, :cutting_width, :size, :ignore_grain_direction, :edge_count, :not_aligned_on_axes)
  Holder = Struct.new(:def, :material_display_name, :get_parts)
  GroupDef = Struct.new(:material_attributes, :std_available)

  def test_check_from_cutlist_to_reports
    Sketchup.define_singleton_method(:read_default) { |_, _, default| default } unless Sketchup.respond_to?(:read_default)
    definition = FakeDefinition.new(nil, FakeFace.new(1, 1, 1))
    definition.define_singleton_method(:entityID) { 7 }
    infos = [ 1, 2 ].map { |i|
      instance = FakeInstance.new(definition)
      instance.define_singleton_method(:manifold?) { false }
      [ i, Info.new([ instance ], ID) ]
    }.to_h
    part_def = PartDef.new('=<b>Door</b>', 'A', false, infos, 100.0, 20.0, Size.new(100.0, 20.0, 0.75), false, 0, false)
    group = Holder.new(GroupDef.new(Attrs.new(2, true, [ Size.new(96.0, 48.0) ], []), true), 'Ply', [ Holder.new(part_def) ])

    check = Ladb::OpenCutList::ProductionCheck.new(CheckModel.new(nil, []))
    parts, placements = check.collect(Struct.new(:groups).new([ group ]))
    issues = Rules.sort(Rules.check(parts) + Rules.check_duplicates(placements))
    assert_equal([ 'Duplicate part', 'Larger than the sheet', 'No edge banding', 'Not a solid' ], issues.map { |issue| issue[:rule] })

    check.instance_variable_set(:@issues, issues)
    check.instance_variable_set(:@part_count, 2)
    assert(check.html.include?('2 parts checked: 2 error(s), 2 warning(s)'))
    assert(check.html.include?('=&lt;b&gt;Door') && !check.html.include?('<b>Door'), 'names are escaped')
    assert(check.csv.include?("'=<b>Door"), 'no formula in the CSV')
    assert_equal(5, check.csv.lines.length)
  end

end
