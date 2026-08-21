import { Route, Routes } from 'react-router-dom'
import Navbar from './components/Navbar'
import Home from './pages/Home'
import Sedan from './pages/Sedan'
import Suv from './pages/Suv'
import PickUp from './pages/PickUp'
import About from './pages/About'

function App() {
  return (
    <>
      <Navbar />
      <Routes>
        <Route path="/" element={<Home />} />
        <Route path="/sedan" element={<Sedan />} />
        <Route path="/suv" element={<Suv />} />
        <Route path="/pick-up" element={<PickUp />} />
        <Route path="/about" element={<About />} />
      </Routes>
    </>
  )
}

export default App
