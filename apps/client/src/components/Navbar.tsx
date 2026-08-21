import { NavLink } from 'react-router-dom'

const links = [
  { to: '/', label: 'Home', end: true },
  { to: '/sedan', label: 'Sedan', end: false },
  { to: '/suv', label: 'Suv', end: false },
  { to: '/pick-up', label: 'Pick-up', end: false },
  { to: '/about', label: 'About', end: false },
]

function Navbar() {
  return (
    <nav className="flex flex-wrap items-center gap-2 bg-slate-900 px-6 py-4">
      {links.map(({ to, label, end }) => (
        <NavLink
          key={to}
          to={to}
          end={end}
          className={({ isActive }) =>
            `rounded-md px-3 py-2 text-sm font-medium transition-colors ${
              isActive
                ? 'bg-slate-700 text-white'
                : 'text-slate-300 hover:bg-slate-800 hover:text-white'
            }`
          }
        >
          {label}
        </NavLink>
      ))}
    </nav>
  )
}

export default Navbar
