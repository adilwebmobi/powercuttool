module Ladb::OpenCutList

  require 'json'
  require 'csv'
  require 'cgi'
  require_relative 'production_rules'
  require_relative '../utils/hash_utils'
  require_relative '../utils/path_utils'
  require_relative '../model/attributes/material_attributes'

  # Pre-flight check of the parts before they go to nesting. Reads the model
  # through the regular cutlist, so what is checked is what will be cut.
  class ProductionCheck

    PREFERENCES_KEY = 'ladb_opencutlist_production'.freeze

    TYPES = {
      MaterialAttributes::TYPE_UNKNOWN => :none,
      MaterialAttributes::TYPE_SOLID_WOOD => :solid_wood,
      MaterialAttributes::TYPE_SHEET_GOOD => :sheet_good,
      MaterialAttributes::TYPE_DIMENSIONAL => :dimensional,
      MaterialAttributes::TYPE_HARDWARE => :hardware
    }.freeze

    def self.show
      model = Sketchup.active_model
      return if model.nil?
      @current.close unless @current.nil?
      @current = ProductionCheck.new(model)
      @current.show
    end

    def initialize(model)
      @model = model
      @scope_path = model.active_path   # What Recheck goes back to, whatever has been selected meanwhile
      @scope = model.selection.to_a
      @options = ProductionRules::DEFAULT_OPTIONS.map { |key, default|
        [ key, Sketchup.read_default(PREFERENCES_KEY, key.to_s, default).to_f ]
      }.to_h
    end

    def close
      @dialog.close unless @dialog.nil?
      @dialog = nil
    end

    def show
      return unless run
      @dialog = UI::HtmlDialog.new(
        :dialog_title => 'OpenCutList - Production Check',
        :preferences_key => "#{PREFERENCES_KEY}_dialog",
        :scrollable => true, :resizable => true, :width => 900, :height => 600
      )
      @dialog.add_action_callback('ocl_select') { |_, index| select(index.to_i) }
      @dialog.add_action_callback('ocl_csv') { |_| export_csv }
      @dialog.add_action_callback('ocl_recheck') { |_, thickness, size| recheck(thickness, size) }
      @dialog.set_html(html)
      @dialog.show
    end

    # Fills @issues. false when there is nothing to check.
    def run
      settings = HashUtils.symbolize_keys(PLUGIN.get_model_preset('cutlist_options'))
      require_relative '../worker/cutlist/cutlist_generate_worker'
      cutlist = CutlistGenerateWorker.new(**settings.merge(
        # Check everything, not only what the Parts List currently shows
        :names_filter => '', :tags_filter => [], :edge_material_names_filter => [], :veneer_material_names_filter => [],
        :part_folding => false
      )).run
      unless cutlist.errors.empty?
        UI.messagebox(cutlist.errors.map { |error| PLUGIN.get_i18n_string(error.is_a?(Array) ? error.first : error) }.join("\n"))
        return false
      end
      parts, placements = collect(cutlist)
      @part_count = placements.length
      @issues = ProductionRules.sort(
        ProductionRules.check(parts, @options) { |value| value.to_f.to_l.to_s } + ProductionRules.check_duplicates(placements)
      )
      true
    end

    # The cutlist as the plain values ProductionRules works on
    def collect(cutlist)
      parts = []
      placements = []
      cutlist.groups.each do |group|
        attributes = group.def.material_attributes
        type = TYPES[attributes.type]
        next if type.nil?   # Edge bandings, veneers... : seen through the panels bearing them
        sizes = type == :sheet_good ? attributes.l_std_sizes.map { |size| [ size.length.to_f, size.width.to_f ] }.select { |size| size.min > 0 } : []
        lengths = type == :dimensional ? attributes.l_std_lengths.map(&:to_f).select { |length| length > 0 } : []
        group.get_parts.each do |part|
          part_def = part.def
          next if part_def.virtual
          infos = part_def.instance_infos.values
          parts << {
            :name => part_def.name, :number => part_def.number.to_s, :material => group.material_display_name.to_s, :type => type,
            :length => part_def.cutting_length.to_f, :width => part_def.cutting_width.to_f, :thickness => part_def.size.thickness.to_f,
            :std_available => group.def.std_available,
            :sizes => sizes, :lengths => lengths,
            :grained => attributes.grained, :ignore_grain => part_def.ignore_grain_direction,
            :edge_count => part_def.edge_count, :not_aligned => part_def.not_aligned_on_axes,
            :open_solid => !infos.empty? && open_solid?(infos.first.entity),
            :paths => infos.map(&:path)
          }
          infos.each do |info|
            placements << {
              :name => part_def.name, :number => part_def.number.to_s, :material => group.material_display_name.to_s,
              :key => [ info.entity.definition.entityID, info.transformation.to_a.map { |v| v.round(3) + 0.0 } ], :path => info.path
            }
          end
        end
      end
      [ parts, placements ]
    end

    # SketchUp only answers for containers without nested ones : those are left out
    def open_solid?(entity)
      return false if entity.definition.entities.any? { |e| e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance) }
      !entity.manifold?
    end

    # -----

    def recheck(thickness, size)
      begin
        @options = { :min_banding_thickness => thickness.to_s.to_l.to_f, :min_part_size => size.to_s.to_l.to_f }
      rescue ArgumentError
        UI.messagebox('Please enter valid lengths.')
        return
      end
      @options.each { |key, value| Sketchup.write_default(PREFERENCES_KEY, key.to_s, value) }
      unless Sketchup.active_model == @model
        UI.messagebox('Another model is now open: run Production Check again from the menu.')
        return
      end
      open_path(@scope_path)
      @model.selection.clear
      scope = @scope.select(&:valid?)
      if scope.empty? && !@scope.empty?
        UI.messagebox('The parts first selected no longer exist: the whole model is checked.')
      end
      @model.selection.add(scope) unless scope.empty?
      @dialog.set_html(html) if run
    end

    def select(index)
      issue = @issues[index]
      return if issue.nil?
      paths = issue[:paths].select { |path| path.all?(&:valid?) }
      if paths.empty?
        UI.messagebox('This part no longer exists: click Recheck.')
        return
      end
      # Only parts of a same container can be selected together
      container = paths.first[0...-1]
      siblings = paths.select { |path| path[0...-1] == container }.map(&:last)
      unless open_path(container)
        open_path(nil)
        siblings = [ paths.first.first ]
      end
      @model.selection.clear
      @model.selection.add(siblings)
      @model.active_view.zoom(@model.selection)
    end

    # false when this version of SketchUp cannot open a container (before 2020)
    def open_path(path)
      path = nil if path.nil? || path.empty? || !path.all?(&:valid?)
      return true if @model.active_path == path
      if @model.respond_to?(:active_path=)
        @model.active_path = path.nil? ? nil : Sketchup::InstancePath.new(path)
        true
      else
        @model.close_active until @model.active_path.nil?
        path.nil?
      end
    rescue ArgumentError   # Locked container
      false
    end

    def export_csv
      file = UI.savepanel('Export Production Check', '', 'production-check.csv')
      return if file.nil?
      file += '.csv' unless file =~ /\.csv\z/i
      File.open(file, 'wb') { |f| f.write(csv) }
    rescue SystemCallError => e
      UI.messagebox("Unable to write the file: #{e.message}")
    end

    def csv
      "\xEF\xBB\xBF" + CSV.generate do |rows|
        rows << [ 'Status', 'Problem', 'No.', 'Part', 'Material', 'Detail', 'Qty' ]
        @issues.each do |issue|
          rows << ([ issue[:level], issue[:rule], issue[:number], issue[:name], issue[:material], issue[:detail] ].map { |value|
            value.to_s =~ /\A[=+\-@]/ ? "'#{value}" : value.to_s   # Never a formula once in Excel
          } + [ issue[:paths].length ])
        end
      end
    end

    def html
      fn_h = lambda { |value| CGI.escapeHTML(value.to_s) }
      error_count = @issues.count { |issue| issue[:level] == ProductionRules::ERROR }
      rows = @issues.each_with_index.map { |issue, index|
        "<tr onclick=\"sketchup.ocl_select(#{index})\"><td class=\"#{issue[:level].downcase}\">#{issue[:level]}</td>" +
          [ :rule, :number, :name, :material, :detail ].map { |key| "<td>#{fn_h.call(issue[key])}</td>" }.join +
          "<td>#{issue[:paths].length}</td></tr>"
      }.join("\n")
      <<-HTML
<!DOCTYPE html>
<html><head><meta charset="utf-8"><style>
body { font: 13px sans-serif; margin: 12px; color: #222; background: #fff; }
table { border-collapse: collapse; width: 100%; margin-top: 10px; }
th, td { border-bottom: 1px solid #ddd; padding: 6px; text-align: left; }
tbody tr { cursor: pointer; } tbody tr:hover { background: #eef4fb; }
.error { background: #c62828; color: #fff; } .warning { background: #ffe082; }
input { width: 70px; } label { margin-right: 12px; }
</style></head><body>
<p><b>#{@part_count} parts checked: #{error_count} error(s), #{@issues.length - error_count} warning(s).</b> Click a row to select the parts.</p>
<label>Edge banding expected from thickness <input id="t" value="#{fn_h.call(@options[:min_banding_thickness].to_l)}"></label>
<label>Small part below <input id="s" value="#{fn_h.call(@options[:min_part_size].to_l)}"></label>
<button onclick="sketchup.ocl_recheck(document.getElementById('t').value, document.getElementById('s').value)">Recheck</button>
<button onclick="sketchup.ocl_csv()">Export CSV</button>
<table><thead><tr><th>Status</th><th>Problem</th><th>No.</th><th>Part</th><th>Material</th><th>Detail</th><th>Qty</th></tr></thead>
<tbody>
#{rows}
</tbody></table>
<p>Not checked: collisions between parts, drilling and hardware positions.</p>
</body></html>
      HTML
    end

  end

end
