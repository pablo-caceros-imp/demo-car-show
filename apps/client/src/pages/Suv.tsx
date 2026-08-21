import suvImage from '../assets/suv.png'

const features = [
  {
    title: 'Ground clearance',
    description: 'A higher ride height lets SUVs clear obstacles, curbs, and rough terrain with confidence.',
  },
  {
    title: 'Cabin and cargo space',
    description: 'A roomy interior with flexible seating and a large cargo area fits passengers, luggage, and gear.',
  },
  {
    title: 'All-wheel / four-wheel drive capability',
    description: 'Available AWD or 4WD systems deliver extra traction on rain, snow, dirt, and light trails.',
  },
  {
    title: 'Towing capacity',
    description: 'Strong engines and robust frames let SUVs tow trailers, boats, and small campers with ease.',
  },
]

const comparisonRows = [
  { aspect: 'Fuel economy', sedan: 'High', suv: 'Medium', pickUp: 'Low' },
  { aspect: 'Comfort', sedan: 'Medium', suv: 'High', pickUp: 'Medium' },
  { aspect: 'Handling', sedan: 'High', suv: 'Medium', pickUp: 'Low' },
  { aspect: 'Cargo capacity', sedan: 'Low', suv: 'High', pickUp: 'Medium' },
]

function Suv() {
  return (
    <div className="mx-auto max-w-3xl px-6 py-10 text-slate-100">
      <img
        src={suvImage}
        alt="SUV"
        className="mx-auto h-auto w-full max-w-xl rounded-lg shadow-lg"
      />

      <h1 className="mt-8 text-3xl font-bold text-white">The SUV</h1>
      <p className="mt-2 text-slate-300">
        Sport Utility Vehicles combine passenger comfort with rugged capability. With spacious
        interiors, elevated ground clearance, and available all-wheel drive, SUVs are built for
        families, road trips, and adventures off the beaten path.
      </p>

      <h2 className="mt-8 text-xl font-semibold text-white">Key features</h2>
      <ul className="mt-3 space-y-3">
        {features.map(({ title, description }) => (
          <li
            key={title}
            className="rounded-md bg-slate-800 px-4 py-3"
          >
            <span className="font-medium text-white">{title}: </span>
            <span className="text-slate-300">{description}</span>
          </li>
        ))}
      </ul>

      <h2 className="mt-8 text-xl font-semibold text-white">Sedan vs. SUV vs. Pick-up</h2>
      <div className="mt-3 overflow-x-auto">
        <table className="w-full border-collapse overflow-hidden rounded-md text-left text-sm">
          <thead>
            <tr className="bg-slate-700 text-white">
              <th className="px-4 py-2 font-semibold">Aspect</th>
              <th className="px-4 py-2 font-semibold">Sedan</th>
              <th className="px-4 py-2 font-semibold">SUV</th>
              <th className="px-4 py-2 font-semibold">Pick-up</th>
            </tr>
          </thead>
          <tbody>
            {comparisonRows.map(({ aspect, sedan, suv, pickUp }, index) => (
              <tr
                key={aspect}
                className={index % 2 === 0 ? 'bg-slate-800' : 'bg-slate-900'}
              >
                <td className="px-4 py-2 font-medium text-white">{aspect}</td>
                <td className="px-4 py-2 text-slate-300">{sedan}</td>
                <td className="px-4 py-2 text-slate-300">{suv}</td>
                <td className="px-4 py-2 text-slate-300">{pickUp}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
    </div>
  )
}

export default Suv
