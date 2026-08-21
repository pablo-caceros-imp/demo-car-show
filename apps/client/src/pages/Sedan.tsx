import sedanImage from '../assets/sedan.png'

const features = [
  {
    title: 'Door design',
    description: 'A 4-door layout that makes it easy for both front and rear passengers to get in and out.',
  },
  {
    title: 'Separate enclosed trunk',
    description: 'A dedicated, enclosed trunk keeps cargo out of sight and separate from the passenger cabin.',
  },
  {
    title: 'Passenger comfort',
    description: 'A low center of gravity and refined cabin design deliver a smooth, comfortable ride.',
  },
  {
    title: 'Handling',
    description: 'A lighter, more aerodynamic body gives sedans nimble, responsive handling on the road.',
  },
]

const comparisonRows = [
  { aspect: 'Fuel economy', sedan: 'High', suv: 'Medium', pickUp: 'Low' },
  { aspect: 'Comfort', sedan: 'High', suv: 'Medium', pickUp: 'Medium' },
  { aspect: 'Handling', sedan: 'High', suv: 'Medium', pickUp: 'Low' },
  { aspect: 'Cargo capacity', sedan: 'Low', suv: 'High', pickUp: 'High' },
]

function Sedan() {
  return (
    <div className="mx-auto max-w-3xl px-6 py-10 text-slate-100">
      <img
        src={sedanImage}
        alt="Sedan"
        className="mx-auto h-auto w-full max-w-xl rounded-lg shadow-lg"
      />

      <h1 className="mt-8 text-3xl font-bold text-white">The Sedan</h1>
      <p className="mt-2 text-slate-300">
        Sedans are one of the most popular vehicle types, prized for their balance of comfort,
        efficiency, and everyday practicality. Their 4-door layout and enclosed trunk make them a
        great choice for daily commuting and family trips alike.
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

export default Sedan
