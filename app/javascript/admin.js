import "@hotwired/turbo-rails"
import Chart from "chart.js/auto"
import Chartkick from "chartkick"
import "chartkick/chart.js"

window.Chartkick = Chartkick

Chart.defaults.font.family = '"Alright Sans", sans-serif'

// Canvas text doesn't repaint when a web font loads after the first draw
document.fonts.load('12px "Alright Sans"').then(() => Chartkick.eachChart((chart) => chart.redraw()))
