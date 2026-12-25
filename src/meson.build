# Everything but the file holding main (), which the tests build too
program_sources = files(
    'Application.vala',
    'AiCheck.vala',
    'AiOffDialog.vala',
    'Stations.vala',
    'ModelsApi.vala',
    'Installer.vala',
    'Player.vala',
    'Radio.vala',
    'Equalizer.vala',
    'Mpris.vala',
    'Power.vala',
    'MainWindow.vala',
)
program_dependencies = [
    dependency('glib-2.0', version: '>= 2.80'),
    dependency('gobject-2.0'),
    dependency('gio-2.0'),
    dependency('marble-core-1'),
    dependency('marble-9'),
    dependency('gtk4', version: '>= 4.14'),
    dependency('granite-9'),
    dependency('libsoup-3.0'),
    dependency('json-glib-1.0'),
    dependency('gstreamer-1.0'),
    meson.get_compiler('vala').find_library('posix'),
]
program_vala_args = ['--pkg', 'config', '--pkg', 'libadwaita-1', '--pkg', 'marble-core-1', '--pkg', 'marble-9', '--vapidir', meson.project_source_root() / 'vapi']
program_c_args = ['-DPKGDATADIR="@0@"'.format(get_option('prefix') / get_option('datadir') / app_id),
                  '-DLOCALEDIR="@0@"'.format(get_option('prefix') / get_option('localedir'))]

executable(
    app_id,
    'main.vala',
    program_sources,
    dependencies: program_dependencies,
    vala_args: program_vala_args,
    c_args: program_c_args,
    install: true
)
