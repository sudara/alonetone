import { Application } from '@hotwired/stimulus'
import './misc/bugsnag'
import PlayerController from './controllers/player_controller'
import SvgCoverController from './controllers/svg_cover_controller'
import TracklistController from './controllers/tracklist_controller'

const application = Application.start()
application.register('player', PlayerController)
application.register('svg-cover', SvgCoverController)
application.register('tracklist', TracklistController)
