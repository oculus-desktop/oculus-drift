schemas = custom_target('test-schemas',
    input: '..' / 'data' / app_id + '.gschema.xml',
    output: 'gschemas.compiled',
    command: [find_program('glib-compile-schemas'), '--targetdir', '@OUTDIR@', meson.project_source_root() / 'data'],
    build_by_default: false,
)

drift = executable('test-drift', 'DriftTest.vala', program_sources,
    dependencies: program_dependencies + [meson.get_compiler('c').find_library('m')],
    vala_args: program_vala_args,
    c_args: program_c_args,
    build_by_default: false,
)

# A bus of the test's own, on which it plays the model service
dbus_run_session = find_program('dbus-run-session', required: false)
if dbus_run_session.found()
    test('drift', dbus_run_session,
        args: ['--', drift],
        depends: schemas,
        env: {'GSETTINGS_SCHEMA_DIR': meson.current_build_dir()},
        timeout: 90,
    )
endif
