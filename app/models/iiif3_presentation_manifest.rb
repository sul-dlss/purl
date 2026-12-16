# frozen_string_literal: true

require 'iiif/presentation'
require 'iiif/v3/presentation'

class Iiif3PresentationManifest < IiifPresentationManifest
  delegate :object?, :geo?, :image?, :map?, :three_d?, :media?, to: :item_type

  # rubocop:disable Metrics/AbcSize, Metrics/MethodLength
  def body
    manifest_data = {
      '@context' => ['http://iiif.io/api/auth/2/context.json', *IIIF::V3::Presentation::CONTEXT],
      'id' => manifest_url,
      'label' => { 'en' => [display_title] },
      'requiredStatement' => {
        'label' => { 'en' => ['Attribution'] },
        'value' => { 'en' => attribution.compact_blank }
      },
      'provider' => [provider],
      'seeAlso' => [{
        'id' => controller.purl_url(druid, format: 'mods'),
        'type' => 'Metadata',
        'format' => 'application/mods+xml'
      }]
    }

    manifest_data['rights'] = iiif_object.license if iiif_object.license
    manifest_data['service'] = [content_search_service] if content_search_service

    manifest = iiif_manifest_class.new(manifest_data)

    # Set behavior to paged if this is a book
    manifest['behavior'] = ['paged'] if book?
    manifest.metadata = iiif_object.iiif3_metadata

    if nav_place
      manifest['navPlace'] = nav_place
      manifest['@context'] += ['http://iiif.io/api/extension/navplace/context.json']
    end

    manifest.summary = { 'en' => [iiif_object.iiif3_summary] } if iiif_object.iiif3_summary.present?

    manifest.viewingDirection = viewing_direction || 'left-to-right'

    manifest.thumbnail = [thumbnail_resource] if thumbnail_resource?

    build_canvases(manifest)
    manifest
  end

  # https://iiif.io/api/presentation/3.0/#provider
  def provider
    {
      'id' => 'https://library.stanford.edu/about',
      'type' => 'Agent',
      'label' => { 'en' => ['Stanford University Libraries'] },
      'homepage' => [
        {
          'id' => 'https://library.stanford.edu/',
          'type' => 'Text',
          'label' => { 'en' => ['Stanford University Libraries Homepage'] },
          'format' => 'text/html'
        }
      ],
      'logo' => [{
        'id' => 'https://stacks.stanford.edu/image/iiif/wy534zh7137/SULAIR_rosette/full/400,/0/default.jpg',
        'format' => 'image/jpeg',
        'type' => 'Image',
        'service' => [iiif_image_v2_service('https://stacks.stanford.edu/image/iiif/wy534zh7137/SULAIR_rosette').to_ordered_hash]
      }]
    }
  end

  def annotation(annotation_id:)
    fileset = page_image_filesets.find { |fileset| fileset.cocina_id == annotation_id }
    annotation_for_file(fileset.primary) if fileset
  end

  def build_canvases(manifest)
    # for each resource sequence (SDR term), create a canvas
    if object? || geo?
      # Geo can't determine "primary", so we just create a "dummy" canvas here.
      # We don't use the canvases for the file viewer and it slows down the metadata viewer when there are a lot of files
      # IIIF v3 requires Manifests to have at least one canvas. https://iiif.io/api/presentation/3.0/#34-structural-properties
      fileset = file_sets.first
      manifest.items << canvas_for_fileset(fileset, file: fileset.files.first)
    elsif book? || image? || map?
      build_image_canvases(manifest)
    else
      build_non_image_canvases(manifest)
    end

    add_virtual_object_canvases(manifest)
  end

  def build_non_image_canvases(manifest)
    file_sets.each do |fs|
      # Sul-embed expects only the files with type 3d for the manifest
      # model-viewer only supports glTF/GLB 3D models (in cocina type == 3d)
      next if three_d? && fs.type != 'https://cocina.sul.stanford.edu/models/resources/3d'

      # For media items, we don't want to add non-image/non-media items to items
      # they belong in rendering
      if media? && !fs.media? && !fs.image?
        manifest.rendering += image_rendering_for_fileset(fs)
      else
        canvas = canvas_for_fileset(fs)
        manifest.items << canvas if canvas
      end
    end
  end

  # Cocina only lists druids for collection objects, not filesets
  # We need to go grab the Purl for the druid
  # It seems like we are only doing this for type images. I am not sure why
  def add_virtual_object_canvases(manifest)
    # For each valid virtual object image, create a canvas for its thumbnail
    members.each do |member_druid|
      member = Purl.find(member_druid.delete_prefix('druid:')).version(:head).iiif_object
      # We are using .thumbail here to get the first image in the object
      thumbnail_fs = member.thumbnail_file_set
      # Overwrite default label for virtual objects
      thumbnail_fs.files.first.fileset_label = member.label
      manifest.items << canvas_for_fileset(thumbnail_fs)
    rescue ResourceRetriever::ResourceNotFound
      Honeybadger.notify('Error occurred retrieving virtual object', context: { druid: member_druid })
    end
  end

  def build_image_canvases(manifest)
    file_sets.each do |fs|
      file = fs.primary || fs.files.first

      if file.image_file? && fs.page_image?
        manifest.items << canvas_for_fileset(fs) if deliverable_file?(file)
      elsif downloadable_file?(file)
        manifest.rendering += image_rendering_for_fileset(fs)
      end
    end
  end

  def attribution
    [copyright || 'Provided by the Stanford University Libraries'].flatten
  end

  def annotation_page(fileset_id:)
    selected_resource = file_sets.find { |fileset| fileset.cocina_id == fileset_id }
    annotation_page_for_file(selected_resource.primary || selected_resource.files.first) if selected_resource
  end

  def canvas_for_fileset(fileset, file: fileset.primary)
    return unless file

    canv = IIIF::V3::Presentation::Canvas.new
    canv['id'] = canvas_url(resource_id: file.fileset_id)
    canv.label = {
      'en' => [file.fileset_label.presence || file.filename]
    }
    canv.rendering = []

    if file.image_file?
      canv.height = file.height
      canv.width = file.width
      if downloadable_file?(file)
        canv.rendering += [binary_resource(
          file,
          label: "Original source file (#{number_to_human_size(file.size)})"
        ).to_ordered_hash]
      end
    end
    canv.items << annotation_page_for_file(file)

    if fileset.files.any?
      thumbnail_canvas = thumbnail_canvas_for_file_group(fileset)
      canvas_type = fileset.audio? ? 'accompanyingCanvas' : 'placeholderCanvas'
      canv[canvas_type] = thumbnail_canvas

      if annotation_files(fileset).present?
        canv['annotations'] =
          [{ id: annotation_list_url(resource_id: fileset.cocina_id), type: 'AnnotationPage' }]
      end

      canv['annotations'] = caption_annotations(fileset) if fileset.media?

      canv.rendering += renderings_for_fileset(fileset)
    end

    canv
  end

  def thumbnail_canvas_for_file_group(fileset)
    return unless fileset.media_file && thumbnail_image

    thumbnail_canvas = IIIF::V3::Presentation::Canvas.new
    thumbnail_canvas['id'] = canvas_url(resource_id: thumbnail_image.filename)
    thumbnail_canvas.label = { 'en' => [thumbnail_image.label.presence || thumbnail_image.filename] }

    if thumbnail_image.image_file?
      thumbnail_canvas.height = thumbnail_image.height
      thumbnail_canvas.width = thumbnail_image.width
    end

    thumbnail_canvas.items << annotation_page_for_file(thumbnail_image)
    thumbnail_canvas
  end

  def caption_annotations(fileset)
    return unless fileset.supplementing_resources.any?

    annotation_page = IIIF::V3::Presentation::AnnotationPage.new
    annotation_page['id'] = "#{annotation_page_url(resource_id: fileset.primary.id)}/supplement"

    fileset.supplementing_resources.each do |supplementing_resource|
      anno = annotation_for_file(supplementing_resource)
      anno.id = annotation_url(resource_id: supplementing_resource.filename)
      anno.motivation = 'supplementing'
      annotation_page.items << anno
    end

    [annotation_page]
  end

  def renderings_for_fileset(fileset)
    fileset.other_resources.filter_map do |other_resource|
      binary_resource(other_resource).to_ordered_hash if downloadable_file?(other_resource)
    end
  end

  def image_rendering_for_fileset(fileset)
    fileset.files.map do |file|
      label = file.fileset_label.present? ? "Download #{file.fileset_label}" : file.filename
      binary_resource(file, label:).to_ordered_hash
    end
  end

  def annotation_page_for_file(file)
    anno_page = IIIF::V3::Presentation::AnnotationPage.new
    anno_page['id'] = annotation_page_url(resource_id: file.fileset_id)
    anno_page.items << annotation_for_file(file)
    anno_page
  end

  def annotation_for_file(file)
    anno = IIIF::V3::Presentation::Annotation.new
    anno['id'] = annotation_url(resource_id: file.fileset_id)
    anno['target'] = canvas_url(resource_id: file.fileset_id)

    anno.body = if file.image_file?
                  image_resource(file)
                else
                  binary_resource(file)
                end

    anno
  end

  def annotation_list(resource_id:)
    fileset = file_sets.find { |fileset| fileset.cocina_id == resource_id }
    return if fileset.blank?

    items = annotation_files(fileset).flat_map { |file| annotations_from_file(file) }
    return if items.empty?

    anno_list = IIIF::V3::Presentation::AnnotationPage.new
    anno_list['id'] = annotation_list_url(resource_id:)
    anno_list.items = items
    anno_list
  end

  def annotation_files(fileset)
    Array(fileset.files).select { |file| %w[annotations georeference].include?(file.role) && file.mimetype == 'application/json' }
  end

  # Use the contents of the file directly as a IIIF annotation (e.g. georeference).
  # Not to be confused with annotation_for_file.
  def annotations_from_file(file)
    json = JSON.parse(rewrite_prod_urls(Faraday.get(stacks_file_url(druid, file.filename)).body))
    return [] unless json['type'] == 'AnnotationPage'

    Array(json['items']).map { |annotation| IIIF::V3::Presentation::Annotation.new(annotation) }
  end

  # Rewrite references to production PURL IIIF URLs to UAT when in UAT.
  # Needed to make static annotation files work correctly in UAT.
  def rewrite_prod_urls(body)
    return body unless Settings.embed.url.start_with? 'https://sul-purl-uat.stanford.edu'

    body.gsub("https://purl.stanford.edu/#{druid}", format(Settings.embed.url, druid:))
  end

  def image_resource(file)
    url = stacks_iiif_base_url(file.druid, file.filename)
    image_url = "#{url}/full/full/0/default.jpg"
    # Stacks resolves Auth v2 probes from file URLs, including for IIIF images.
    auth_probe = probe_service(file, stacks_version_file_url(file.druid, file.filename))

    img_res = IIIF::V3::Presentation::ImageResource.new
    img_res['id'] = image_url
    img_res.format = 'image/jpeg'
    img_res.height = file.height
    img_res.width = file.width

    image_service = iiif_image_v2_service(url)
    image_service.service = [auth_probe]
    image_service['services'] = case file.access.view
                                when 'stanford'
                                  [iiif_stacks_v1_login_service]
                                when 'location-based'
                                  [iiif_location_auth_service]
                                else
                                  []
                                end

    img_res.service = [image_service, auth_probe]

    img_res
  end

  def stacks_version
    iiif_object.version_id
  end

  def stacks_version_file_url(druid, filename)
    # we can only get versions paths in sul-embed if we pass a parameter.
    # if we are just doing purl/druid we need to return the simple path
    return stacks_file_url(druid, filename) if iiif_object.head?

    "#{Settings.stacks.url}/v2/file/#{druid}/version/#{stacks_version}/#{ERB::Util.url_encode(filename)}"
  end

  def binary_resource(resource, label: resource.filename)
    bin_res = IIIF::V3::Presentation::Resource.new
    file_url = stacks_version_file_url(resource.druid, resource.filename)
    bin_res['id'] = file_url
    bin_res['type'] = iiif_resource_type(resource)
    bin_res['label'] = { 'en' => [label] }
    bin_res.format = resource.mimetype

    bin_res.service = [probe_service(resource, file_url)]

    bin_res
  end

  def probe_service(file, file_url)
    IIIF::V3::Presentation::Service.new(
      'id' => "#{Settings.stacks.url}/iiif/auth/v2/probe?id=#{URI.encode_uri_component(file_url)}",
      'type' => 'AuthProbeService2',
      'errorHeading' => { 'en' => ['No access'] },
      'errorNote' => { 'en' => ['You do not have permission to access this resource'] }
    ).tap do |probe_service|
      probe_service.service = case file.access.view
                              when 'world'
                                # We only need this because a probe service MUST have one or more access services and
                                # we want to run the probe service so that it can redirect to the streaming server.
                                # See https://iiif.io/api/auth/2.0/#probe-service-description
                                [iiif_v2_access_service_external_public]
                              when 'location-based'
                                [iiif_v2_location_restricted]
                              else
                                [iiif_v2_access_service_active]
                              end
    end
  end

  def iiif_resource_type(resource)
    case resource.mimetype
    when /^image/
      'Image'
    when /^video/
      'Video'
    when /^audio/
      'Sound'
    when /^text/, %r{^application/pdf}
      if three_d?
        'Dataset'
      else
        'Text'
      end
    when %r{^application/vnd.threejs\+json}
      'Model'
    else
      'Dataset'
    end
  end

  def thumbnail_resource
    return unless thumbnail_image

    thumb = IIIF::V3::Presentation::ImageResource.new
    thumb['type'] = 'Image'
    thumb['id'] = representative_thumbnail
    thumb.format = 'image/jpeg'
    thumb.service = [iiif_image_v2_service(thumbnail_base_uri)]
    thumb.height = thumbnail_image.thumbnail_height
    thumb.width = thumbnail_image.thumbnail_width
    thumb
  end

  def thumbnail_resource?
    thumbnail_image.present?
  end

  def iiif_image_v2_service(id)
    IIIF::V3::Presentation::Service.new(
      'id' => id,
      'type' => 'ImageService2',
      'profile' => Settings.stacks.iiif_profile
    )
  end

  # The user will not be required to interact with an authentication system,
  # the client is expected to already have the authorizing aspect
  def iiif_v2_access_service_external_public
    IIIF::V3::Presentation::Service.new(
      'type' => 'AuthAccessService2',
      'profile' => 'external',
      'label' => { 'en' => ['Public users'] }
    ).tap do |service|
      service.service = [iiif_v2_access_token_service]
    end
  end

  # The user will be required to visit the user interface of an external authentication system.
  # https://iiif.io/api/auth/2.0/#active-interaction-pattern
  # accessType is a non-standard extension so clients (e.g. sul-embed) can tell this apart from the
  # location-restricted service, which has the same profile and id.
  def iiif_v2_access_service_active
    IIIF::V3::Presentation::Service.new(
      'id' => "#{Settings.stacks.url}/auth/iiif",
      'type' => 'AuthAccessService2',
      'profile' => 'active',
      'accessType' => 'stanford',
      'label' => { 'en' => ['Stanford users: log in to access all available features'] },
      'confirmLabel' => { 'en' => ['Log in'] }
    ).tap do |service|
      service.service = [iiif_v2_access_token_service]
    end
  end

  # accessType is a non-standard extension; see iiif_v2_access_service_active
  def iiif_v2_location_restricted
    IIIF::V3::Presentation::Service.new(
      'id' => "#{Settings.stacks.url}/auth/iiif",
      'type' => 'AuthAccessService2',
      'profile' => 'active',
      'accessType' => 'location-based',
      'label' => { 'en' => ['Restricted content cannot be accessed from your location'] },
      'confirmLabel' => { 'en' => ['Restricted content cannot be accessed from your location'] }
    ).tap do |service|
      service.service = [iiif_v2_access_token_service]
    end
  end

  def iiif_v2_access_token_service
    IIIF::V3::Presentation::Service.new(
      'id' => "#{Settings.stacks.url}/iiif/auth/v2/token",
      'type' => 'AuthAccessTokenService2',
      'errorHeading' => { 'en' => ['Something went wrong'] },
      'errorNote' => { 'en' => ['Could not get a token.'] }
    )
  end

  def iiif_stacks_v1_login_service
    IIIF::V3::Presentation::Service.new(
      '@context' => 'http://iiif.io/api/auth/1/context.json',
      'id' => "#{Settings.stacks.url}/auth/iiif",
      'profile' => 'http://iiif.io/api/auth/1/login',
      'label' => 'Log in to access all available features.',
      'confirmLabel' => 'Login',
      'failureHeader' => 'Unable to authenticate',
      'failureDescription' => 'The authentication service cannot be reached' \
                              '. If your browser is configured to block pop-up windows, try allow' \
                              'ing pop-up windows for this site before attempting to log in again.',
      'service' => [
        {
          '@id' => "#{Settings.stacks.url}/image/iiif/token",
          'profile' => 'http://iiif.io/api/auth/1/token'
        },
        {
          '@id' => "#{Settings.stacks.url}/Shibboleth.sso/Logout",
          'profile' => 'http://iiif.io/api/auth/1/logout',
          'label' => 'Logout'
        }
      ]
    )
  end

  def iiif_location_auth_service
    IIIF::V3::Presentation::Service.new(
      'profile' => 'http://iiif.io/api/auth/1/external',
      'label' => 'External Authentication Required',
      'failureHeader' => 'Restricted Material',
      'failureDescription' => 'Restricted content cannot be accessed from your location',
      'service' => [
        {
          '@id' => "#{Settings.stacks.url}/image/iiif/token",
          'profile' => 'http://iiif.io/api/auth/1/token'
        }
      ]
    )
  end
  # rubocop:enable Metrics/AbcSize, Metrics/MethodLength

  def annotation_page_url(**kwargs)
    controller.url_for([:annotation_page, :iiif3, :purl, { id: druid, **kwargs }])
  end

  def iiif_manifest_class
    if collection?
      IIIF::V3::Presentation::Collection
    else
      IIIF::V3::Presentation::Manifest
    end
  end
end
