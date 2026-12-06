import os.path

app = defines['app']
files = [app]
symlinks = {'Applications': '/Applications'}
icon = os.path.join(app, 'Contents', 'Resources', 'Unmoor.icns')
format = 'UDZO'
window_rect = ((240, 200), (508, 286))
show_status_bar = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
default_view = 'icon-view'
icon_size = 108
text_size = 13
icon_locations = {'Unmoor.app': (135, 132), 'Applications': (372, 132)}
